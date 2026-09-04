import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { json, requireUser } from "../_shared/http.ts";

const removeUserStorage = async (client: ReturnType<typeof createClient>, userID: string) => {
  const { data: buckets, error: bucketError } = await client.storage.listBuckets();
  if (bucketError) throw new Error("storage_cleanup_failed");
  for (const bucket of buckets ?? []) {
    const { data: objects, error } = await client.storage.from(bucket.id).list(userID, { limit: 1_000 });
    if (error) throw new Error("storage_cleanup_failed");
    const paths = (objects ?? []).filter((item) => item.id).map((item) => `${userID}/${item.name}`);
    if (paths.length > 0) {
      const { error: removeError } = await client.storage.from(bucket.id).remove(paths);
      if (removeError) throw new Error("storage_cleanup_failed");
    }
  }
};

Deno.serve(async (request) => {
  if (request.method !== "DELETE") return json(405, { error: "method_not_allowed" });

  try {
    const user = await requireUser(request);
    const client = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    );
    await removeUserStorage(client, user.id);
    const { error: migrationReportError } = await client
      .from("legacy_migration_errors")
      .delete()
      .eq("user_id", user.id);
    if (migrationReportError) return json(500, { error: "account_deletion_failed" });
    const { error } = await client.auth.admin.deleteUser(user.id);
    if (error) return json(500, { error: "account_deletion_failed" });
    return json(200, { deleted: true });
  } catch (error) {
    const unauthorized = String(error).includes("unauthorized");
    return json(unauthorized ? 401 : 500, { error: unauthorized ? "unauthorized" : "account_deletion_failed" });
  }
});
