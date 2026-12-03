import {expect, it, vi} from "vitest";
import {deleteAccount, resumeDeletions} from "../src/account";
import {sha256Hex} from "../src/sms";
import {FakeDb} from "./helpers";

class AccountsDb extends FakeDb {
  async listIds(path: string) {
    const ids = [...this.docs.keys()].filter(key => key.startsWith(path + "/"))
      .map(key => key.slice(path.length + 1).split("/")[0]!);
    return {ids: [...new Set(ids)], next: undefined};
  }
  async matchingIds(path: string, field: string, value: string) {
    const {ids} = await this.listIds(path);
    return ids.filter(id => this.docs.get(path + "/" + id)?.[field] === value);
  }
}

it("resumes interrupted deletion by UID and leaves a re-registered phone account alone", async () => {
  const db = new AccountsDb();
  const sms = "sms_codes/" + await sha256Hex("998901234567");
  for (const path of [sms, "users/old", "users/old/custom_foods/a", "users/old/preferences/history",
    "users/old/food_logs/day", "admins/old", "users/other"]) db.docs.set(path, {});
  db.docs.set("courses/a/lessons/b", {uploadedBy: "old", updatedBy: "other"});
  db.docs.set("video_uploads/s", {uid: "old"});
  const identity = {phoneForUid: vi.fn(async () => "+998901234567"), deleteUid: vi.fn(async () => {})};
  const bucket = {list: vi.fn(async () => []), delete: vi.fn(), put: vi.fn()};
  bucket.list.mockRejectedValueOnce(new Error("storage unavailable"));
  const deps = {db, identity, profile: {bucket, publicBaseUrl: ""}};
  await expect(deleteAccount(deps, "old")).rejects.toThrow();
  expect(identity.deleteUid).not.toHaveBeenCalled();
  await resumeDeletions(deps);
  expect(identity.deleteUid).toHaveBeenCalledWith("old");
  expect([...db.docs.keys()].sort()).toEqual(["account_deletions/old", "courses/a/lessons/b", "users/other"]);
  expect(db.docs.get("courses/a/lessons/b")).toEqual({uploadedBy: null, updatedBy: "other"});
  db.docs.set(sms, {fresh: true});
  db.docs.set("users/new", {name: "New profile"});
  await deleteAccount(deps, "old");
  expect(db.docs.get(sms)?.fresh).toBe(true);
  expect(db.docs.has("users/new")).toBe(true);
});
