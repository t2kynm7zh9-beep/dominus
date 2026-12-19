import { chromium } from "playwright";
import assert from "node:assert/strict";

const baseURL = process.env.DOMINUS_E2E_BASE_URL || "http://127.0.0.1:4173";
const runId = `${Date.now()}-${Math.random().toString(16).slice(2)}`;
const password = `Dominus-E2E-${runId}-SafePassword!`;
const accountA = { email: `gallery-a-${runId}@example.test`, password };
const accountB = { email: `gallery-b-${runId}@example.test`, password };

const browser = await chromium.launch({ headless: true });
const contextA = await browser.newContext();
const contextB = await browser.newContext();
const pageA = await contextA.newPage();
const pageB = await contextB.newPage();
const marker = `e2e-private-gallery-${Date.now()}-${Math.random().toString(16).slice(2)}`;
const png = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l1sAAAAASUVORK5CYII=",
  "base64"
);
let ownerId;
let objectPath;
let uploadedId;

async function signup(page, account) {
  await page.goto(baseURL + "/#connect", { waitUntil: "domcontentloaded" });
  await page.waitForFunction(
    () => document.querySelector("#authStatus")?.textContent?.includes("Forbindelse til Supabase oprettet."),
    null,
    { timeout: 20000 }
  );
  await page.locator("#authEmail").fill(account.email);
  await page.locator("#authPassword").fill(account.password);
  await page.locator("#ageDeclaration").check();
  await page.locator("#signupBtn").click();
  await page.waitForFunction(
    () => document.querySelector("#authStatus")?.textContent?.includes("18+-erklæring er registreret"),
    null,
    { timeout: 30000 }
  );
  await page.waitForFunction(
    () => document.querySelector("#appSessionStatus")?.textContent?.trim() === "Logget ind",
    null,
    { timeout: 20000 }
  );
  const assurance = await page.evaluate(async () => {
    const client = window.dominusSupabase;
    if (!client) throw new Error("Supabase browser client was not initialized");
    const { data, error } = await client.rpc("can_submit_profile_consent");
    if (error) throw error;
    return data === true;
  });
  assert.equal(assurance, true, "Both E2E accounts must have a current 18+ declaration");
}

async function galleryTab(page) {
  await page.locator("#tab-profile").click();
  await page.locator("#privateGalleryStatus").waitFor({ state: "visible" });
  await page.waitForFunction(() => {
    const text = document.querySelector("#privateGalleryStatus")?.textContent || "";
    return text.includes("galleri") || text.includes("billede");
  }, null, { timeout: 15000 });
}

try {
  await signup(pageA, accountA);
  await signup(pageB, accountB);

  const identities = await Promise.all([pageA, pageB].map(page => page.evaluate(async () => {
    const { data, error } = await window.dominusSupabase.auth.getUser();
    if (error) throw error;
    return data.user?.id || null;
  })));
  assert.ok(identities[0] && identities[1], "Both accounts must resolve to authenticated users");
  assert.notEqual(identities[0], identities[1], "The two browser contexts must represent different users");
  ownerId = identities[0];
  const activePairCount = await pageA.evaluate(async ({ a, b }) => {
    const { data, error } = await window.dominusSupabase.from("relationships")
      .select("id")
      .eq("status", "active")
      .or(`and(initiator_id.eq.${a},invitee_id.eq.${b}),and(initiator_id.eq.${b},invitee_id.eq.${a})`);
    if (error) throw error;
    return data?.length || 0;
  }, { a: identities[0], b: identities[1] });
  assert.equal(activePairCount, 0, "Fresh local E2E accounts must not already have an active relationship");

  await galleryTab(pageA);
  await pageA.locator("#privateGalleryFile").setInputFiles({
    name: "private-gallery-e2e.png",
    mimeType: "image/png",
    buffer: png
  });
  await pageA.locator("#privateGalleryCaption").fill(marker);
  await pageA.evaluate(() => {
    const client = window.dominusSupabase;
    const originalFrom = client.storage.from.bind(client.storage);
    client.storage.from = bucket => {
      const api = originalFrom(bucket);
      const originalUpload = api.upload.bind(api);
      api.upload = async (...args) => {
        const result = await originalUpload(...args);
        window.__dominusGalleryStorageError = result.error?.message || null;
        return result;
      };
      return api;
    };
  });
  await pageA.locator("#privateGalleryUploadBtn").click();
  await pageA.waitForFunction(() => {
    const text = document.querySelector("#privateGalleryStatus")?.textContent || "";
    return text.includes("billede(r) i dit private galleri") ||
      text.includes("Dit galleri er endnu tomt") ||
      text.includes("kunne ikke") || text.includes("mislykkedes");
  }, null, { timeout: 20000 });
  const galleryStatus = await pageA.locator("#privateGalleryStatus").textContent();
  const storageError = await pageA.evaluate(() => window.__dominusGalleryStorageError || null);
  assert.match(galleryStatus || "", /billede\(r\) i dit private galleri/,
    `Owner gallery upload did not complete: ${galleryStatus}; Storage error: ${storageError || "not reached"}`);

  const fixture = await pageA.evaluate(async caption => {
    const client = window.dominusSupabase;
    const { data, error } = await client.from("private_gallery_items")
      .select("id,owner_id,object_path,caption")
      .eq("caption", caption)
      .single();
    if (error) throw error;
    return data;
  }, marker);
  assert.equal(fixture.owner_id, ownerId);
  assert.equal(fixture.caption, marker, "The uploaded caption must be stored for the owner");
  uploadedId = fixture.id;
  objectPath = fixture.object_path;
  await pageA.locator("#privateGalleryItems").getByText(marker).waitFor({ timeout: 20000 });

  await galleryTab(pageB);
  const outsiderRead = await pageB.evaluate(async ({ ownerId, objectPath, marker }) => {
    const client = window.dominusSupabase;
    const metadata = await client.from("private_gallery_items")
      .select("id,owner_id,object_path,caption")
      .eq("owner_id", ownerId)
      .eq("caption", marker);
    const object = await client.storage.from("private-galleries").download(objectPath);
    return {
      metadataError: metadata.error?.message || null,
      visibleRows: metadata.data?.length ?? null,
      storageDenied: Boolean(object.error),
      blobReturned: Boolean(object.data)
    };
  }, { ownerId, objectPath, marker });

  assert.equal(outsiderRead.metadataError, null, "RLS should safely return no row, not expose a server error");
  assert.equal(outsiderRead.visibleRows, 0, "Account B must not read Account A's private gallery metadata");
  assert.equal(outsiderRead.storageDenied, true, "Account B must be denied the private Storage object");
  assert.equal(outsiderRead.blobReturned, false, "No private image bytes may be returned to Account B");

  console.log(JSON.stringify({
    result: "PASS",
    checks: [
      "two independent authenticated browser contexts",
      "two fresh accounts created through the real signup flow",
      "both accounts have current 18+ assurance",
      "account A uploads a private gallery image",
      "account B cannot read account A gallery metadata",
      "account B cannot download account A private Storage object"
    ]
  }, null, 2));
} finally {
  if (ownerId && objectPath && uploadedId) {
    try {
      await pageA.evaluate(async ({ objectPath, uploadedId }) => {
        const client = window.dominusSupabase;
        await client.storage.from("private-galleries").remove([objectPath]);
        await client.from("private_gallery_items").delete().eq("id", uploadedId);
      }, { objectPath, uploadedId });
    } catch (error) {
      console.error("E2E cleanup warning:", error?.message || error);
    }
  }
  await contextA.close();
  await contextB.close();
  await browser.close();
}
