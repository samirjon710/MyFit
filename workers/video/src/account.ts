import type {FirestoreRest} from "./firestore";
import type {IdentityRest} from "./identity";
import {deleteProfileImages, profilePrefix, type ProfileDeps} from "./profile";
import {sha256Hex} from "./sms";

interface AccountDeps {
  db: Pick<FirestoreRest, "get" | "commit" | "listIds" | "matchingIds" | "beginTransaction" | "rollback">;
  identity: Pick<IdentityRest, "phoneForUid" | "deleteUid">;
  profile: ProfileDeps;
}

export async function deleteAccount(deps: AccountDeps, uid: string) {
  profilePrefix(uid); // Validate before using the UID in any storage path.
  const {db, identity} = deps;
  const marker = `account_deletions/${uid}`;
  if (!(await db.get(marker))) {
    const phone = await identity.phoneForUid(uid);
    const sms = phone && `sms_codes/${await sha256Hex(phone.replace(/\D/g, ""))}`;
    // Compare-and-create ensures a retry cannot remove the new account's OTP.
    await db.commit([
      {kind: "create", path: marker, fields: {stage: "pending"}},
      ...(sms && await db.get(sms) ? [{kind: "delete" as const, path: sms}] : []),
    ]);
  }
  if ((await db.get(marker))?.fields.stage === "done") return;
  await finishDeletion(deps, uid);
}

async function finishDeletion({db, identity, profile}: AccountDeps, uid: string) {
  const root = `users/${uid}`;
  await deleteProfileImages(profile, uid, {});
  for (const collection of ["custom_foods", "preferences", "food_logs"]) {
    const path = `${root}/${collection}`;
    while (true) {
      const {ids} = await db.listIds(path);
      if (!ids.length) break;
      await db.commit(ids.map(id => ({kind: "delete", path: `${path}/${id}`})));
    }
  }
  const admin = `admins/${uid}`;
  if (await db.get(admin)) await db.commit([{kind: "delete", path: admin}]);
  while (true) {
    const ids = await db.matchingIds("video_uploads", "uid", uid);
    if (!ids.length) break;
    await db.commit(ids.map(id => ({kind: "delete", path: `video_uploads/${id}`})));
  }
  // Keep shared lessons, but detach the former editor/author.
  let next: string | undefined;
  do {
    const page = await db.listIds("courses", next);
    for (const course of page.ids) {
      const lessons = `courses/${course}/lessons`;
      for (const field of ["uploadedBy", "updatedBy"]) {
        while (true) {
          const ids = await db.matchingIds(lessons, field, uid);
          if (!ids.length) break;
          for (const id of ids) {
            const path = `${lessons}/${id}`;
            await detachAuthor(db, path, field, uid);
          }
        }
      }
    }
    next = page.next;
  } while (next);
  if (await db.get(root)) await db.commit([{kind: "delete", path: root}]);
  await identity.deleteUid(uid);
  await db.commit([{kind: "set", path: `account_deletions/${uid}`, fields: {stage: "done"}}]);
}

async function detachAuthor(db: AccountDeps["db"], path: string, field: string, uid: string) {
  const tx = await db.beginTransaction();
  if ((await db.get(path, tx))?.fields[field] === uid) {
    await db.commit([{kind: "update", path, fields: {[field]: null}}], tx);
  } else {
    await db.rollback(tx);
  }
}

export async function resumeDeletions(deps: AccountDeps) {
  const pending = await deps.db.matchingIds("account_deletions", "stage", "pending");
  for (const uid of pending) {
    try {
      await finishDeletion(deps, uid);
    } catch {
      console.error("Account cleanup needs retry");
    }
  }
}
