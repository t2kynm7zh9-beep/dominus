import { chromium } from "playwright";
import assert from "node:assert/strict";

const baseURL = process.env.DOMINUS_E2E_BASE_URL || "http://127.0.0.1:4173";
const runId = `${Date.now()}-${Math.random().toString(16).slice(2)}`;
const password = `Dominus-E2E-${runId}-SafePassword!`;
const accountA = { email: `tasks-top-${runId}@example.test`, password };
const accountB = { email: `tasks-bottom-${runId}@example.test`, password };
const title = `E2E-opgave-${runId}`;
const description = "Gennemfør den aftalte, ufarlige testaktivitet og skriv en kort tilbagemelding. Færdigkriterium: tilbagemeldingen er gemt.";
const browser = await chromium.launch({ headless: true });
const contextA = await browser.newContext();
const contextB = await browser.newContext();
const pageA = await contextA.newPage();
const pageB = await contextB.newPage();
let relationshipId;
let taskId;
let galleryPhotoId;
let galleryPhotoPath;
let topGalleryPhotoId;
let topGalleryPhotoPath;

async function signup(page, account) {
  await page.goto(baseURL + "/#connect", { waitUntil: "domcontentloaded" });
  await page.waitForFunction(
    () => document.querySelector("#authStatus")?.textContent?.includes("Forbindelse til Supabase oprettet."),
    null, { timeout: 20000 }
  );
  await page.locator("#authEmail").fill(account.email);
  await page.locator("#authPassword").fill(account.password);
  await page.locator("#ageDeclaration").check();
  await page.locator("#signupBtn").click();
  await page.waitForFunction(
    () => document.querySelector("#authStatus")?.textContent?.includes("18+-erklæring er registreret"),
    null, { timeout: 30000 }
  );
  await page.waitForFunction(
    () => document.querySelector("#appSessionStatus")?.textContent?.trim() === "Logget ind",
    null, { timeout: 20000 }
  );
  const assurance = await page.evaluate(async () => {
    const { data, error } = await window.dominusSupabase.rpc("can_submit_profile_consent");
    if (error) throw error;
    return data === true;
  });
  assert.equal(assurance, true, "Each account must have current 18+ assurance");
}

async function publishProfile(page, suffix) {
  await page.locator("#tab-profile").click();
  await page.locator("#profileHandle").waitFor({ state: "visible", timeout: 15000 });
  await page.locator("#profileHandle").fill(`e2e_${suffix}_${runId.replace(/[^a-z0-9]/gi, "").slice(-12)}`);
  await page.locator("#profileDisplayName").fill(`E2E ${suffix}`);
  await page.locator("#profileConsent").check();
  await page.locator("#profilePublish").check();
  await page.locator("#saveProfileBtn").click();
  await page.waitForFunction(
    () => document.querySelector("#profileEditorStatus")?.textContent?.includes("Profilen er gemt og synlig"),
    null, { timeout: 20000 }
  );
}

async function openDynamic(page) {
  await page.locator("#tab-dynamic").click();
  await page.locator("#dynamic").waitFor({ state: "visible", timeout: 10000 });
  await page.waitForFunction(
    () => {
      const status = document.querySelector("#dynamicStatus")?.textContent || "";
      return status.includes("DYNAMIC er klar") || status.includes("kunne ikke") ||
        status.includes("kræver") || status.includes("Log ind") || status.includes("låst");
    },
    null, { timeout: 20000 }
  ).catch(() => null);
  const status = await page.locator("#dynamicStatus").textContent();
  if (!status?.includes("DYNAMIC er klar")) {
    const diagnostic = await page.evaluate(async () => {
      const client = window.dominusSupabase;
      const session = await client?.auth.getSession();
      const assurance = await client?.rpc("can_submit_profile_consent");
      return {
        email: session?.data?.session?.user?.email || null,
        userId: session?.data?.session?.user?.id || null,
        assurance: assurance?.data ?? null,
        assuranceError: assurance?.error?.message || null
      };
    });
    throw new Error("DYNAMIC did not become ready: " + JSON.stringify({ status, diagnostic }));
  }
  await page.waitForFunction(async () => {
    const client = window.dominusSupabase;
    const { data } = await client.auth.getSession();
    const userId = data.session?.user?.id;
    const topics = new Set(client.realtime.channels
      .filter(channel => channel.state === "joined")
      .map(channel => channel.topic));
    return Boolean(userId &&
      topics.has(`realtime:dynamic-role-changes-${userId}`) &&
      topics.has(`realtime:dynamic-task-updates-${userId}`)
    );
  }, null, { timeout: 15000 });
}

try {
  await signup(pageA, accountA);
  await signup(pageB, accountB);

  // The safety center must be available from the main navigation without
  // opening a relationship room or chat, and its shortcuts must land on the
  // relevant independent app areas.
  await pageA.setViewportSize({ width: 390, height: 844 });
  await pageA.locator("#tab-help").click();
  await pageA.locator("#help").waitFor({ state: "visible", timeout: 10000 });
  const mobileTabs = await pageA.locator("#tabs [role='tab']").evaluateAll(nodes =>
    nodes.map(node => {
      const rect = node.getBoundingClientRect();
      return { label: node.textContent.trim(), left: rect.left, right: rect.right, width: rect.width };
    })
  );
  assert.equal(mobileTabs.length, 6, "All six main navigation tabs must remain available on mobile");
  assert.ok(mobileTabs.every(tab => tab.width > 0 && tab.left >= 0 && tab.right <= 390),
    "The six-tab navigation must fit within a 390px mobile viewport: " + JSON.stringify(mobileTabs));
  assert.ok(mobileTabs.every((tab, index) => index === 0 || tab.left >= mobileTabs[index - 1].right - 1),
    "Mobile navigation tabs must not overlap: " + JSON.stringify(mobileTabs));
  await pageA.setViewportSize({ width: 1280, height: 720 });
  assert.equal(await pageA.locator("#relationshipRoomDialog").isVisible(), false,
    "Help must not require an open relationship room or chat");
  await pageA.locator("#helpOpenDynamic").click();
  await pageA.locator("#dynamic").waitFor({ state: "visible", timeout: 10000 });
  await pageA.locator("#tab-help").click();
  await pageA.locator("#helpOpenConnect").click();
  await pageA.locator("#connect").waitFor({ state: "visible", timeout: 10000 });
  assert.equal(await pageA.locator(".connect-search-details").evaluate(node => node.open), true,
    "Help must expose the private-ID profile area for block/report actions");
  await pageA.locator("#tab-help").click();
  await pageA.locator("#helpOpenProfile").click();
  await pageA.locator("#profile").waitFor({ state: "visible", timeout: 10000 });
  await pageA.locator("#tab-help").click();
  await pageA.locator("#helpOpenIntelligence").click();
  await pageA.locator("#intelligence").waitFor({ state: "visible", timeout: 10000 });
  await pageA.locator("#tab-connect").click();

  await Promise.all([publishProfile(pageA, "top"), publishProfile(pageB, "bottom")]);

  const ids = await Promise.all([pageA, pageB].map(page => page.evaluate(async () => {
    const { data, error } = await window.dominusSupabase.auth.getUser();
    if (error) throw error;
    return data.user?.id;
  })));
  assert.ok(ids[0] && ids[1] && ids[0] !== ids[1], "Two separate authenticated users are required");

  // Create and accept the relationship through the actual CONNECT and
  // DYNAMIC interfaces. No direct relationship-table writes are used here.
  const publicIdText = await pageB.locator("#profilePublicId").textContent();
  const publicId = publicIdText?.match(/DOM-[0-9A-F]{32}/i)?.[0];
  assert.ok(publicId, "The invitee must have a shareable DOMINUS ID");

  const ownPublicIds = await Promise.all([pageA, pageB].map(page => page.evaluate(async () => {
    const { data, error } = await window.dominusSupabase.rpc("get_my_public_id");
    if (error) throw error;
    return data;
  })));
  assert.ok(ownPublicIds.every(id => /^DOM-[0-9A-F]{32}$/.test(id)),
    "Both participants must have their own exact DOMINUS ID");

  // Exact DOMINUS-ID lookup is a private, user-initiated path. It must work
  // when both profiles are hidden, while public profile reads remain denied.
  for (const page of [pageA, pageB]) {
    const hidden = await page.evaluate(async () => {
      const { data: userData, error: userError } = await window.dominusSupabase.auth.getUser();
      if (userError) throw userError;
      const { error } = await window.dominusSupabase.from("profiles")
        .update({ is_visible: false }).eq("id", userData.user.id);
      if (error) throw error;
      return userData.user.id;
    });
    assert.ok(hidden, "Each participant must be able to hide their own public profile");
  }

  const privateDiscovery = await Promise.all([
    pageA.evaluate(async targetId => {
      const { data, error } = await window.dominusSupabase.rpc("lookup_profile_by_public_id", { p_public_id: targetId });
      if (error) throw error;
      const { data: publicRows, error: publicError } = await window.dominusSupabase.from("profiles")
        .select("id").eq("id", (Array.isArray(data) ? data[0]?.id : data?.id) || "00000000-0000-0000-0000-000000000000");
      if (publicError) throw publicError;
      return { found: Array.isArray(data) ? data.length : Number(Boolean(data)), publiclyVisibleRows: publicRows.length };
    }, ownPublicIds[1]),
    pageB.evaluate(async targetId => {
      const { data, error } = await window.dominusSupabase.rpc("lookup_profile_by_public_id", { p_public_id: targetId });
      if (error) throw error;
      const profile = Array.isArray(data) ? data[0] : data;
      const { data: publicRows, error: publicError } = await window.dominusSupabase.from("profiles")
        .select("id").eq("id", profile?.id || "00000000-0000-0000-0000-000000000000");
      if (publicError) throw publicError;
      return { found: Array.isArray(data) ? data.length : Number(Boolean(data)), publiclyVisibleRows: publicRows.length };
    }, ownPublicIds[0])
  ]);
  assert.deepEqual(privateDiscovery, [
    { found: 1, publiclyVisibleRows: 0 },
    { found: 1, publiclyVisibleRows: 0 }
  ], "Both participants can resolve the other's exact shared ID while neither hidden profile is publicly readable");

  // Verify the actual Connect UI uses the private exact-ID path while hidden,
  // rather than relying only on a direct RPC assertion.
  await pageA.locator("#tab-connect").click();
  await pageA.locator(".connect-search-details").evaluate(node => { node.open = true; });
  await pageA.locator("#connectSearch").fill(ownPublicIds[1]);
  await pageA.locator("#connectResultsCount")
    .getByText("1 profil fundet via DOMINUS-ID.", { exact: true })
    .waitFor({ state: "visible", timeout: 15000 });

  for (const page of [pageA, pageB]) {
    const restored = await page.evaluate(async () => {
      const { data: userData, error: userError } = await window.dominusSupabase.auth.getUser();
      if (userError) throw userError;
      const { error } = await window.dominusSupabase.from("profiles")
        .update({ is_visible: true }).eq("id", userData.user.id);
      if (error) throw error;
      return true;
    });
    assert.equal(restored, true, "Restore public visibility for the remaining Connect browser workflow");
  }

  await pageA.locator("#tab-connect").click();
  await pageA.locator(".connect-search-details").evaluate(node => { node.open = true; });
  await pageA.locator("#connectSearch").fill(publicId);
  // Wait for the exact-ID lookup result, not a possibly stale discovery card.
  await pageA.locator("#connectResultsCount")
    .getByText("1 profil fundet via DOMINUS-ID.", { exact: true })
    .waitFor({ state: "visible", timeout: 15000 });
  const exactProfileCard = pageA.locator("#profiles .discover-card").filter({ hasText: "E2E bottom" });
  await exactProfileCard.waitFor({ state: "visible", timeout: 15000 });
  await exactProfileCard.locator("details.discover-more").evaluate(node => { node.open = true; });
  await exactProfileCard.getByRole("button", { name: "Rapportér" }).click();
  await pageA.locator("#reportDialog").waitFor({ state: "visible", timeout: 10000 });
  await pageA.locator("#reportCategory").selectOption("other");
  await pageA.locator("#reportDetails").fill("Automatisk to-bruger-test af rapporteringsflowet.");
  await pageA.locator("#reportSubmit").click();
  await pageA.waitForFunction(
    () => document.querySelector("#connectStatus")?.textContent?.includes("Din rapport er sendt til gennemgang."),
    null, { timeout: 15000 }
  );
  await exactProfileCard.getByRole("button", { name: "Jeg vil være styrende part for dig" }).click();
  // Confirm the click reached the asynchronous send handler and that it
  // returned a terminal UI result before checking the recipient's DB view.
  await pageA.waitForFunction(() => {
    const message = document.getElementById("connectStatus")?.textContent || "";
    return Boolean(message && !message.includes("Sender Connect-anmodning") &&
      !message.includes("ID'et matcher en profil"));
  }, null, { timeout: 15000 });
  const connectSenderStatus = await pageA.locator("#connectStatus").textContent();
  // Private-ID invitations may intentionally be hidden from the sender's
  // relationship listing. Verify delivery through the recipient's authorized
  // view, which is the participant who must act on the invitation.
  const invitation = await pageB.waitForFunction(async ({ topId, bottomId }) => {
    const { data, error } = await window.dominusSupabase.from("relationships")
      .select("id,status,initiator_relation_role,invitee_relation_role")
      .eq("initiator_id", topId).eq("invitee_id", bottomId).eq("status", "pending")
      .maybeSingle();
    if (error) throw error;
    return data || false;
  }, { topId: ids[0], bottomId: ids[1] }, { timeout: 20000 }).then(handle => handle.jsonValue());
  const connectStatusText = connectSenderStatus || "Connect-status ikke tilgængelig";
  assert.ok(invitation?.id,
    "The Connect invitation must persist and be visible to its recipient. Sender UI status: " + (connectStatusText || "(tom)"));
  assert.equal(invitation.status, "pending", "The invitation must remain pending until the invitee accepts");
  assert.equal(invitation.initiator_relation_role, "dominant",
    "The inviter's selected role must be stored on the relationship: " + JSON.stringify(invitation));
  assert.equal(invitation.invitee_relation_role, "slave",
    "The invitee's complementary role must be stored on the relationship: " + JSON.stringify(invitation));

  // Reload the recipient context after delivery so the acceptance assertion
  // exercises the persisted invitation, not a stale pre-invitation view.
  await pageB.reload({ waitUntil: "domcontentloaded" });
  await openDynamic(pageB);
  // Capture the real RPC result. A transient read error must not end the
  // wait early and turn a still-pending invitation into a misleading failure.
  await pageB.evaluate(() => {
    const client = window.dominusSupabase;
    const originalRpc = client.rpc.bind(client);
    client.rpc = async (functionName, args, options) => {
      const result = await originalRpc(functionName, args, options);
      if (functionName === "respond_to_relationship_invitation") {
        window.__dominusInvitationRpcTrace = {
          args,
          data: result.data ? { id: result.data.id, status: result.data.status } : null,
          error: result.error ? {
            code: result.error.code,
            message: result.error.message,
            details: result.error.details,
            hint: result.error.hint
          } : null
        };
      }
      return result;
    };
  });
  const approveInvitation = pageB.getByRole("button", { name: "Godkend rollefordelingen" });
  await approveInvitation.waitFor({ state: "visible", timeout: 20000 });
  await approveInvitation.click();

  // Wait for the actual asynchronous invitation RPC to finish before reading
  // the persisted row. This keeps the browser assertion tied to the real action.
  await pageB.waitForFunction(
    () => window.__dominusInvitationRpcTrace !== undefined,
    null,
    { timeout: 20000 }
  );
  const acceptanceRpcTrace = await pageB.evaluate(() => window.__dominusInvitationRpcTrace);
  const acceptanceUiStatus = await pageB.locator("#dynamicStatus").textContent();
  const acceptanceRead = await pageB.evaluate(async relationshipId => {
    const { data, error } = await window.dominusSupabase.from("relationships")
      .select("id,status,accepted_at,initiator_relation_role,invitee_relation_role")
      .eq("id", relationshipId).maybeSingle();
    return {
      data,
      error: error ? { code: error.code, message: error.message, details: error.details, hint: error.hint } : null
    };
  }, invitation.id);
  const accepted = acceptanceRead.data;
  assert.equal(accepted?.status, "active",
    "Invitee must accept the relationship through DYNAMIC. " +
    JSON.stringify({ acceptanceUiStatus, acceptanceRpcTrace, acceptanceRead }));
  assert.ok(accepted?.accepted_at,
    "Accepted relationship must have a server-managed acceptance timestamp. " +
    JSON.stringify({ acceptanceUiStatus, acceptanceRead }));
  assert.equal(accepted.initiator_relation_role, "dominant",
    "The accepted relationship must retain the inviter's governing role");
  assert.equal(accepted.invitee_relation_role, "slave",
    "The accepted relationship must retain the invitee's subordinate role");
  relationshipId = accepted.id;

  // Participant B's draft must remain private. Once activated, the same list
  // becomes visible to A only through the active relationship-scoped read path.
  // Consent and private draft are created through the participant-facing UI.
  await pageB.locator("#tab-profile").click();
  await pageB.locator("#boundaryProfileCard").scrollIntoViewIfNeeded();
  await pageB.locator("#boundaryConsentCheck").check();
  await pageB.locator("#grantBoundaryConsent").click();
  await pageB.locator('#boundaryProfileFields [data-attribute="physical_contact"]').waitFor({ state: "visible", timeout: 15000 });
  await pageB.locator('#boundaryProfileFields [data-attribute="physical_contact"]').selectOption("none");
  await pageB.locator("#saveBoundaryDraft").click();
  await pageB.waitForFunction(() => document.querySelector("#boundaryProfileStatus")?.textContent?.includes("Status: draft"), null, { timeout: 15000 });

  // Reload after creating the test relationship so the task scenario starts
  // from a deterministic, fully loaded relationship context on both accounts.
  await Promise.all([
    pageA.reload({ waitUntil: "domcontentloaded" }),
    pageB.reload({ waitUntil: "domcontentloaded" })
  ]);
  await Promise.all([openDynamic(pageA), openDynamic(pageB)]);
  await pageA.locator(".relationship-boundary-list").getByText("Din relation har ikke delt en aktiv grænseliste.").waitFor({ state: "visible", timeout: 15000 });
  await pageA.locator('#dynamic [data-relationship-online-toggle="' + relationshipId + '"]').waitFor({ state: "visible", timeout: 15000 });
  assert.equal(await pageB.locator('#dynamic [data-relationship-online-toggle="' + relationshipId + '"]').count(), 0,
    "Sub/Slave must not see the online visibility control in the Control Room");

  // Online presence is relationship-scoped and controlled only by Top.
  // Verify the actual rendered indicator from the other authenticated account,
  // then withdraw the preference and ensure the indicator disappears.
  await Promise.all([
    pageA.locator("#tab-connect").click(),
    pageB.locator("#tab-connect").click()
  ]);
  const topPresenceToggle = pageA.locator(
    '#connectRelationshipRooms [data-relationship-online-toggle="' + relationshipId + '"]'
  );
  const slaveRelationshipCard = pageB.locator("#connectRelationshipRooms .relationship-room-card")
    .filter({ hasText: "E2E top" });
  await topPresenceToggle.waitFor({ state: "visible", timeout: 15000 });
  await slaveRelationshipCard.waitFor({ state: "visible", timeout: 15000 });
  assert.equal(await slaveRelationshipCard.locator("[data-relationship-online-toggle]").count(), 0,
    "Sub/Slave must not receive a control for publishing their own online presence");
  await topPresenceToggle.check();
  const topUserId = ids[0];
  const slaveViewOfTop = slaveRelationshipCard.locator(".online-presence");
  await slaveViewOfTop.waitFor({ state: "visible", timeout: 15000 });
  const onlineLookup = await pageB.evaluate(async targetUserId => {
    const { data, error } = await window.dominusSupabase.rpc("get_online_status", {
      p_user_ids: [targetUserId]
    });
    if (error) throw error;
    return (data || []).some(row => row.user_id === targetUserId);
  }, topUserId);
  assert.equal(onlineLookup, true, "The assigned Sub/Slave must receive the opted-in Top online indicator");
  await topPresenceToggle.uncheck();
  await slaveViewOfTop.waitFor({ state: "hidden", timeout: 15000 });
  const onlineAfterWithdrawal = await pageB.evaluate(async targetUserId => {
    const { data, error } = await window.dominusSupabase.rpc("get_online_status", {
      p_user_ids: [targetUserId]
    });
    if (error) throw error;
    return (data || []).some(row => row.user_id === targetUserId);
  }, topUserId);
  assert.equal(onlineAfterWithdrawal, false, "Withdrawing online visibility must immediately remove the indicator");
  await Promise.all([openDynamic(pageA), openDynamic(pageB)]);

  // Exercise the private physical Roulette path through its real dialog:
  // Top sees the option only for an active physical context, the result stays
  // invisible to Sub/Slave, and a decline closes it without a consequence.
  await pageA.locator("#tab-connect").click();
  const activeChatId = await pageA.evaluate(async id => {
    const { data, error } = await window.dominusSupabase.from("chat_conversations")
      .select("id,status").eq("relationship_id", id).eq("status", "active").maybeSingle();
    if (error) throw error;
    return data?.id || null;
  }, relationshipId);
  assert.ok(activeChatId, "Connect acceptance must automatically open the relationship chat");
  await pageA.evaluate(async ({ conversationId, id }) => {
    await window.dominusOpenChatConversation(conversationId, id);
  }, { conversationId: activeChatId, id: relationshipId });
  await pageA.locator("#chatThread .chat-thread").waitFor({ state: "visible", timeout: 15000 });
  await pageB.locator("#tab-connect").click();
  await pageB.evaluate(async ({ conversationId, id }) => {
    await window.dominusOpenChatConversation(conversationId, id);
  }, { conversationId: activeChatId, id: relationshipId });
  await pageB.locator("#chatThread .chat-thread").waitFor({ state: "visible", timeout: 15000 });
  const chatSmokeMessage = "E2E-chat-" + runId;
  await pageA.locator('#chatThread textarea[aria-label="Skriv en besked"]').fill(chatSmokeMessage);
  await pageA.locator("#chatThread").getByRole("button", { name: "Send besked" }).click();
  await pageB.locator("#chatThread").getByText(chatSmokeMessage, { exact: true })
    .waitFor({ state: "visible", timeout: 20000 });
  await pageA.locator("#chatThread").getByRole("button", { name: "Relationsprofil" }).click();
  await pageA.locator("#relationshipRoomDialog").waitFor({ state: "visible", timeout: 10000 });
  await pageA.locator("#roomOpenRoulette").waitFor({ state: "visible", timeout: 10000 });
  await pageA.locator("#roomOpenRoulette").click();
  await pageA.locator("#rouletteDialog").waitFor({ state: "visible", timeout: 10000 });
  await pageA.locator("#rouletteContext").selectOption("in_person");
  await pageA.locator("#rouletteDisplayMode").waitFor({ state: "visible", timeout: 10000 });
  await pageA.locator("#rouletteDisplayMode").selectOption("top_only");
  await pageA.locator("#categories button[aria-label^='Udfordring']").click();
  await pageA.locator("#rouletteClothing").fill("Behageligt tøj");
  await pageA.locator("#rouletteEquipment").fill("Ingen");
  await pageA.locator("#rouletteTimeframe").selectOption({ label: "15 minutter" });
  // Capture the exact private-round RPC and the persisted row so a failed
  // assertion distinguishes creation, RLS visibility, and option persistence.
  await pageA.evaluate(() => {
    const client = window.dominusSupabase;
    const originalRpc = client.rpc.bind(client);
    client.rpc = async (functionName, args, options) => {
      const result = await originalRpc(functionName, args, options);
      if (functionName === "create_top_only_roulette_session_with_options") {
        window.__dominusPrivateRouletteTrace = {
          args,
          data: result.data,
          error: result.error ? {
            code: result.error.code, message: result.error.message,
            details: result.error.details, hint: result.error.hint
          } : null
        };
      }
      return result;
    };
  });
  await pageA.locator("#wheel").click();
  await pageA.waitForFunction(() => window.__dominusPrivateRouletteTrace !== undefined,
    null, { timeout: 20000 });
  const privateRouletteTrace = await pageA.evaluate(() => window.__dominusPrivateRouletteTrace);
  const privatePhysicalRead = await pageA.evaluate(async sessionId => {
    if (!sessionId) return { data: null, error: null };
    const { data, error } = await window.dominusSupabase.from("roulette_sessions")
      .select("id,display_mode,delivery_mode,interaction_mode,task_options,status,created_by")
      .eq("id", sessionId).maybeSingle();
    return {
      data,
      error: error ? { code: error.code, message: error.message, details: error.details, hint: error.hint } : null
    };
  }, privateRouletteTrace.data);
  const privatePhysicalSession = privatePhysicalRead.data;
  assert.equal(privateRouletteTrace.error, null,
    "Private physical Roulette RPC must succeed: " + JSON.stringify(privateRouletteTrace));
  assert.equal(privatePhysicalRead.error, null,
    "Creator must be able to read their private physical Roulette result: " + JSON.stringify(privatePhysicalRead));
  assert.equal(privatePhysicalSession?.status, "revealed",
    "Private physical Roulette must reveal only to its creator before verbal consent. " +
    JSON.stringify({ privateRouletteTrace, privatePhysicalRead }));
  const slaveCanReadPrivateResult = await pageB.evaluate(async sessionId => {
    const { data, error } = await window.dominusSupabase.from("roulette_sessions")
      .select("id").eq("id", sessionId);
    if (error) throw error;
    return data?.length > 0;
  }, privatePhysicalSession.id);
  assert.equal(slaveCanReadPrivateResult, false,
    "Sub/Slave must not be able to read a private physical Roulette result");
  pageA.once("dialog", dialog => dialog.accept());
  await pageA.locator("#resultArea").getByRole("button", { name: "Afslå", exact: true }).click();
  await pageA.waitForFunction(async sessionId => {
    const { data, error } = await window.dominusSupabase.from("roulette_sessions")
      .select("status").eq("id", sessionId).maybeSingle();
    if (error) throw error;
    return data?.status === "declined";
  }, privatePhysicalSession.id, { timeout: 15000 });
  await pageA.locator("#rouletteClose").click();
  await Promise.all([openDynamic(pageA), openDynamic(pageB)]);

  await pageB.locator("#tab-profile").click();
  await pageB.locator("#activateBoundaryProfile").click();
  await pageB.waitForFunction(() => document.querySelector("#boundaryProfileStatus")?.textContent?.includes("Status: active"), null, { timeout: 15000 });
  await pageA.reload({ waitUntil: "domcontentloaded" });
  await openDynamic(pageA);
  await pageA.locator(".relationship-boundary-list").getByText("Fysisk kontakt: Ingen").waitFor({ state: "visible", timeout: 15000 });
  await pageA.locator("#tab-profile").click();
  await pageA.waitForFunction(id => [...document.querySelector("#relationshipBoundarySelect").options].some(option => option.value === id), relationshipId, { timeout: 15000 });
  await pageA.locator("#relationshipBoundarySelect").selectOption(relationshipId);
  await pageA.locator("#relationshipBoundaryViewItems").getByText("Ingen", { exact: true })
    .waitFor({ state: "visible", timeout: 15000 });

  // Verify the reverse sharing direction as well: A independently owns and
  // activates a list, which becomes visible only to B in this relationship.
  await pageA.locator("#tab-profile").click();
  await pageA.locator("#boundaryProfileCard").scrollIntoViewIfNeeded();
  await pageA.locator("#boundaryConsentCheck").check();
  await pageA.locator("#grantBoundaryConsent").click();
  await pageA.locator('#boundaryProfileFields [data-attribute="physical_contact"]').waitFor({ state: "visible", timeout: 15000 });
  await pageA.locator('#boundaryProfileFields [data-attribute="physical_contact"]').selectOption("non_intimate");
  await pageA.locator("#activateBoundaryProfile").click();
  await pageA.waitForFunction(() => document.querySelector("#boundaryProfileStatus")?.textContent?.includes("Status: active"), null, { timeout: 15000 });
  await pageB.reload({ waitUntil: "domcontentloaded" });
  await openDynamic(pageB);
  await pageB.locator(".relationship-boundary-list")
    .getByText("Fysisk kontakt: Ikke-intim").waitFor({ state: "visible", timeout: 15000 });
  await pageB.locator("#tab-profile").click();
  await pageB.waitForFunction(id => [...document.querySelector("#relationshipBoundarySelect").options].some(option => option.value === id), relationshipId, { timeout: 15000 });
  await pageB.locator("#relationshipBoundarySelect").selectOption(relationshipId);
  await pageB.locator("#relationshipBoundaryViewItems").getByText("Ikke-intim", { exact: true })
    .waitFor({ state: "visible", timeout: 15000 });

  // Withdrawal by the owner must immediately remove only that owner's shared
  // list from the partner view; it must not expose the list elsewhere.
  pageA.once("dialog", dialog => dialog.accept());
  await pageA.locator("#withdrawBoundaryConsent").click();
  await pageA.locator("#grantBoundaryConsent").waitFor({ state: "visible", timeout: 15000 });
  await pageA.waitForFunction(() => {
    const consent = document.querySelector("#boundaryConsentCheck");
    return Boolean(consent && !consent.disabled && !consent.checked);
  }, null, { timeout: 15000 });
  await pageB.reload({ waitUntil: "domcontentloaded" });
  await openDynamic(pageB);
  await pageB.locator(".relationship-boundary-list")
    .getByText("Din relation har ikke delt en aktiv grænseliste.")
    .waitFor({ state: "visible", timeout: 15000 });
  await pageB.locator("#tab-profile").click();
  await pageB.waitForFunction(id => [...document.querySelector("#relationshipBoundarySelect").options].some(option => option.value === id), relationshipId, { timeout: 15000 });
  await pageB.locator("#relationshipBoundarySelect").selectOption(relationshipId);
  await pageB.locator("#relationshipBoundaryViewStatus")
    .getByText("har ikke delt en aktiv grænseliste", { exact: false })
    .waitFor({ state: "visible", timeout: 15000 });

  // Participant A is still on the profile screen after withdrawing consent.
  // Return to DYNAMIC before asserting the relationship task modules.
  await Promise.all([openDynamic(pageA), openDynamic(pageB)]);
  await pageA.locator(".dominus-control-room").waitFor({ state: "visible", timeout: 20000 }).catch(() => null);
  const controlRoomDiagnostic = await pageA.evaluate(async () => {
    const client = window.dominusSupabase;
    const { data: session } = await client.auth.getSession();
    const { data: rows, error } = await client.from("relationships")
      .select("id,status,initiator_id,invitee_id,initiator_relation_role,invitee_relation_role")
      .in("status", ["active","paused","ended"]);
    return {
      userId: session.session?.user?.id || null,
      activeRelationshipId: window.dominusActiveRelationshipId || null,
      relationships: rows || [],
      relationshipReadError: error ? { code:error.code, message:error.message } : null,
      roomChooser: document.querySelector(".relationship-room-chooser")?.innerText || null,
      controlRoomText: document.querySelector(".dominus-control-room")?.innerText || null,
      taskPanelCount: document.querySelectorAll(".task-planning-panel").length,
      dynamicStatus: document.querySelector("#dynamicStatus")?.textContent || null
    };
  });
  assert.ok(controlRoomDiagnostic.taskPanelCount > 0,
    "The governing participant must receive the task-planning panel. " +
    JSON.stringify(controlRoomDiagnostic));
  await pageA.locator(".task-planning-panel").waitFor({ state: "visible", timeout: 5000 });
  await pageB.locator(".slave-task-module").waitFor({ state: "visible", timeout: 20000 });

  // Independent observer separates Realtime delivery from the app inbox renderer.
  await pageB.evaluate(async relationshipId => {
    const client = window.dominusSupabase;
    window.__taskRealtimeObserverEvents = [];
    const channel = client.channel("e2e-task-observer-" + relationshipId)
      .on("postgres_changes", {
        event: "INSERT", schema: "public", table: "relationship_tasks",
        filter: "relationship_id=eq." + relationshipId
      }, payload => window.__taskRealtimeObserverEvents.push(payload.new));
    window.__taskRealtimeObserverChannel = channel;
    await new Promise((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error("Independent task observer did not join")), 10000);
      channel.subscribe(status => {
        if (status === "SUBSCRIBED") { clearTimeout(timeout); resolve(); }
        if (status === "CHANNEL_ERROR" || status === "TIMED_OUT") {
          clearTimeout(timeout); reject(new Error("Independent task observer status: " + status));
        }
      });
    });
  }, relationshipId);

  await pageA.locator(".task-plan-title").fill(title);
  await pageA.locator(".task-plan-description").fill(description);
  await pageA.getByRole("button", { name: "Send opgave til accept" }).click();
  // The UI handler inserts asynchronously and then reloads the sent-task list.
  // Wait for that persisted UI state before querying the row independently.
  await pageA.locator(".task-sent-list").getByText(title).waitFor({ state: "visible", timeout: 20000 });

  const taskFixture = await pageA.evaluate(async titleValue => {
    const { data, error } = await window.dominusSupabase.from("relationship_tasks")
      .select("id,status,created_by,assigned_to")
      .eq("title", titleValue).single();
    if (error) throw new Error("Task row was not readable after UI confirmation: " + JSON.stringify(error));
    return data;
  }, title);
  taskId = taskFixture.id;
  assert.equal(taskFixture.status, "proposed");
  assert.equal(taskFixture.created_by, ids[0]);
  assert.equal(taskFixture.assigned_to, ids[1]);

  const recipientRead = await pageB.evaluate(async id => {
    const { data, error } = await window.dominusSupabase.from("relationship_tasks")
      .select("id,status,created_by,assigned_to").eq("id", id).maybeSingle();
    return { data, error: error ? { code: error.code, message: error.message } : null };
  }, taskId);
  const realtimeObserved = await pageB.waitForFunction(
    () => (window.__taskRealtimeObserverEvents || []).length > 0,
    null, { timeout: 8000 }
  ).then(() => true).catch(() => false);
  if (!recipientRead.data || !realtimeObserved) {
    const diagnostics = await pageB.evaluate(() => ({
      observerEvents: window.__taskRealtimeObserverEvents || [],
      channelState: window.__taskRealtimeObserverChannel?.state || null,
      channels: window.dominusSupabase.realtime.channels.map(channel => ({
        topic: channel.topic, state: channel.state
      }))
    }));
    throw new Error("Recipient task delivery diagnostics: " + JSON.stringify({
      recipientRead, realtimeObserved, diagnostics
    }));
  }

  const recipientCard = pageB.locator(".task-inbox-card").filter({ hasText: title });
  await recipientCard.waitFor({ state: "visible", timeout: 20000 });
  await recipientCard.getByRole("button", { name: "Acceptér opgave" }).click();
  await recipientCard.getByText("Accepteret · i gang").waitFor({ timeout: 20000 });

  const taskAcceptedStatus = pageA.locator(".task-sent-list").getByText("Accepteret · i gang");
  await taskAcceptedStatus.waitFor({ timeout: 20000 });

  const response = pageB.locator(".task-inbox-card").filter({ hasText: title }).locator("textarea");
  await response.fill("Testen er gennemført, og færdigkriteriet er opfyldt.");
  await pageB.locator(".task-inbox-card").filter({ hasText: title })
    .getByRole("button", { name: "Gem tilbagemelding" }).click();
  const savedResponse = "Testen er gennemført, og færdigkriteriet er opfyldt.";
  // The response editor intentionally remains in the task card after save.
  // Verify persistence against the database instead of waiting for the textarea
  // to disappear; its continued presence is part of the normal UI.
  await pageB.waitForFunction(async ({ id, expected }) => {
    const { data, error } = await window.dominusSupabase.from("relationship_tasks")
      .select("response_note").eq("id", id).single();
    return !error && data?.response_note === expected;
  }, { id: taskId, expected: savedResponse }, { timeout: 20000 });
  // The polling query above verifies persistence. The final independent read below,
  // after task completion, verifies that the response remains stored across the
  // subsequent lifecycle transition without relying on an immediate second read.

  await pageB.locator(".task-inbox-card").filter({ hasText: title })
    .getByRole("button", { name: "Markér som udført" }).click();
  await pageB.locator(".task-inbox-group").filter({ hasText: "Afsluttet" })
    .getByText(title).waitFor({ timeout: 20000 });
  await pageA.locator(".task-sent-list").getByText("Færdigmeldt", { exact: true }).waitFor({ timeout: 20000 });

  const finalRow = await pageA.evaluate(async id => {
    const { data, error } = await window.dominusSupabase.from("relationship_tasks")
      .select("status,response_note,accepted_at,completed_at")
      .eq("id", id).single();
    if (error) throw error;
    return data;
  }, taskId);
  assert.equal(finalRow.status, "completed");
  assert.equal(finalRow.response_note, "Testen er gennemført, og færdigkriteriet er opfyldt.");
  assert.ok(finalRow.accepted_at, "Accept timestamp must be recorded");
  assert.ok(finalRow.completed_at, "Completion timestamp must be recorded");


  // A Sub/Slave uploads a private gallery image. The governing participant
  // selects it as the relationship-only profile photo through the control room.
  await pageB.locator("#tab-profile").click();
  await pageB.locator("#privateGalleryStatus").waitFor({ state: "visible", timeout: 15000 });
  await pageB.locator("#privateGalleryFile").setInputFiles({
    name: "relationship-photo-e2e.png",
    mimeType: "image/png",
    buffer: Buffer.from(
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l1sAAAAASUVORK5CYII=",
      "base64"
    )
  });
  const photoCaption = `E2E-relationsfoto-${runId}`;
  await pageB.locator("#privateGalleryCaption").fill(photoCaption);
  await pageB.locator("#privateGalleryUploadBtn").click();
  await pageB.waitForFunction(() => {
    const value = document.querySelector("#privateGalleryStatus")?.textContent || "";
    return value.includes("billede(r) i dit private galleri") ||
      value.includes("kunne ikke") || value.includes("mislykkedes");
  }, null, { timeout: 20000 });
  const photoUploadStatus = await pageB.locator("#privateGalleryStatus").textContent();
  assert.match(photoUploadStatus || "", /billede\(r\) i dit private galleri/,
    `Sub/Slave private gallery upload failed: ${photoUploadStatus}`);
  const galleryPhoto = await pageB.evaluate(async caption => {
    const { data, error } = await window.dominusSupabase.from("private_gallery_items")
      .select("id,owner_id,object_path,caption")
      .eq("caption", caption).single();
    if (error) throw new Error("Uploaded relationship photo not found: " + JSON.stringify(error));
    return data;
  }, photoCaption);
  assert.equal(galleryPhoto.owner_id, ids[1], "The selected photo must belong to the Sub/Slave");
  galleryPhotoId = galleryPhoto.id;
  galleryPhotoPath = galleryPhoto.object_path;

  // The governing participant must always see the Sub/Slave's own gallery,
  // even though the Sub/Slave has no control over that relationship access.
  await pageA.locator("#tab-profile").click();
  await pageA.locator("#privateGalleryRelationship").selectOption(relationshipId);
  await pageA.locator("#privateGalleryItems").getByText(photoCaption).waitFor({ state: "visible", timeout: 15000 });
  const governingCanReadSlaveGallery = await pageA.evaluate(async ({ ownerId, caption }) => {
    const client = window.dominusSupabase;
    const { data, error } = await client.from("private_gallery_items")
      .select("id,owner_id,object_path,caption").eq("owner_id", ownerId).eq("caption", caption).single();
    if (error) throw error;
    const { data: blob, error: downloadError } = await client.storage.from("private-galleries")
      .download(data.object_path);
    return { ownerMatches: data.owner_id === ownerId, downloaded: Boolean(blob), downloadError: downloadError?.message || null };
  }, { ownerId: ids[1], caption: photoCaption });
  assert.equal(governingCanReadSlaveGallery.ownerMatches, true);
  assert.equal(governingCanReadSlaveGallery.downloaded, true,
    "The governing participant must always be able to download the Sub/Slave's gallery image");

  // A Sub/Slave cannot revoke the governing participant's default access.
  const forbiddenGalleryChange = await pageB.evaluate(async relationshipId => {
    const { data, error } = await window.dominusSupabase.rpc("set_relationship_gallery_access", {
      p_relationship_id: relationshipId, p_enabled: false
    });
    return { data, error: error ? { code:error.code, message:error.message } : null };
  }, relationshipId);
  assert.ok(forbiddenGalleryChange.error,
    "The Sub/Slave must not be able to change relationship gallery access");
  await pageA.reload({ waitUntil: "domcontentloaded" });
  await pageA.locator("#tab-profile").click();
  await pageA.locator("#privateGalleryRelationship").selectOption(relationshipId);
  await pageA.locator("#privateGalleryItems").getByText(photoCaption).waitFor({ state: "visible", timeout: 15000 });

  // Upload a separate Top-owned image. Only the governing participant may
  // grant or revoke the Sub/Slave's access to this gallery.
  const topPhotoCaption = `E2E-top-gallery-${runId}`;
  await pageA.locator("#privateGalleryRelationship").selectOption("");
  await pageA.locator("#privateGalleryFile").setInputFiles({
    name: "top-private-gallery-e2e.png",
    mimeType: "image/png",
    buffer: Buffer.from(
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l1sAAAAASUVORK5CYII=",
      "base64"
    )
  });
  await pageA.locator("#privateGalleryCaption").fill(topPhotoCaption);
  await pageA.locator("#privateGalleryUploadBtn").click();
  await pageA.waitForFunction(() => {
    const value = document.querySelector("#privateGalleryStatus")?.textContent || "";
    return value.includes("billede(r) i dit private galleri") || value.includes("Billedet er gemt");
  }, null, { timeout: 20000 });
  const topGalleryItem = await pageA.evaluate(async caption => {
    const { data, error } = await window.dominusSupabase.from("private_gallery_items")
      .select("id,owner_id,object_path,caption").eq("caption", caption).single();
    if (error) throw error;
    return data;
  }, topPhotoCaption);
  assert.equal(topGalleryItem.owner_id, ids[0]);
  topGalleryPhotoId = topGalleryItem.id;
  topGalleryPhotoPath = topGalleryItem.object_path;

  const governingGalleryToggle = pageA.locator('#privateGallerySharing input[aria-label^="Del mit galleri med"]');
  await governingGalleryToggle.waitFor({ state: "visible", timeout: 15000 });
  assert.equal(await governingGalleryToggle.isChecked(), false,
    "Top's own gallery must be private until explicitly shared");
  await governingGalleryToggle.check();
  await pageA.waitForFunction(() => document.querySelector("#privateGalleryStatus")?.textContent?.includes("Galleriet deles i denne relation."), null, { timeout: 15000 });

  await pageB.reload({ waitUntil: "domcontentloaded" });
  await pageB.locator("#tab-profile").click();
  await pageB.locator("#privateGalleryRelationship").selectOption(relationshipId);
  await pageB.locator("#privateGalleryItems").getByText(topPhotoCaption).waitFor({ state: "visible", timeout: 15000 });
  const subCanReadGrantedTopGallery = await pageB.evaluate(async ({ ownerId, caption }) => {
    const { data, error } = await window.dominusSupabase.from("private_gallery_items")
      .select("id,owner_id,caption").eq("owner_id", ownerId).eq("caption", caption).single();
    if (error) throw error;
    return data.owner_id === ownerId;
  }, { ownerId: ids[0], caption: topPhotoCaption });
  assert.equal(subCanReadGrantedTopGallery, true, "Sub/Slave can see Top's gallery only after Top grants access");

  await pageA.reload({ waitUntil: "domcontentloaded" });
  await pageA.locator("#tab-profile").click();
  const topToggleAfterReload = pageA.locator('#privateGallerySharing input[aria-label^="Del mit galleri med"]');
  await topToggleAfterReload.waitFor({ state: "visible", timeout: 15000 });
  await topToggleAfterReload.uncheck();
  await pageA.waitForFunction(() => document.querySelector("#privateGalleryStatus")?.textContent?.includes("Deling er trukket tilbage i denne relation."), null, { timeout: 15000 });
  await pageB.reload({ waitUntil: "domcontentloaded" });
  await pageB.locator("#tab-profile").click();
  await pageB.locator("#privateGalleryRelationship").selectOption(relationshipId);
  await pageB.waitForFunction(() => document.querySelector("#privateGalleryStatus")?.textContent?.includes("Der er ingen billeder tilgængelige i dette galleri."), null, { timeout: 15000 });

  // The Top-owned gallery being closed must not affect Top's automatic access
  // to the Sub/Slave's gallery.
  await pageA.locator("#privateGalleryRelationship").selectOption(relationshipId);
  await pageA.locator("#privateGalleryItems").getByText(photoCaption).waitFor({ state: "visible", timeout: 15000 });

  await pageA.reload({ waitUntil: "domcontentloaded" });
  await openDynamic(pageA);
  await pageA.locator(".relationship-photo-select").waitFor({ state: "visible", timeout: 20000 });
  await pageA.locator(".relationship-photo-select").selectOption(galleryPhotoId);
  await pageA.getByRole("button", { name: "Brug som relationsprofilbillede" }).click();
  await pageA.locator(".relationship-private-photo-image").waitFor({ state: "visible", timeout: 20000 });
  const selectedPhotoA = await pageA.evaluate(async relationshipId => {
    const { data, error } = await window.dominusSupabase.rpc("get_my_relationship_private_profile_photo", {
      p_relationship_id: relationshipId
    });
    if (error) throw error;
    return data;
  }, relationshipId);
  assert.equal(selectedPhotoA.gallery_item_id, galleryPhotoId,
    "The governing participant must be able to read the selected relationship photo");

  await pageB.reload({ waitUntil: "domcontentloaded" });
  await openDynamic(pageB);
  await pageB.locator(".relationship-private-photo-image").waitFor({ state: "visible", timeout: 20000 });
  const selectedPhotoB = await pageB.evaluate(async relationshipId => {
    const { data, error } = await window.dominusSupabase.rpc("get_my_relationship_private_profile_photo", {
      p_relationship_id: relationshipId
    });
    if (error) throw error;
    return data;
  }, relationshipId);
  assert.equal(selectedPhotoB.gallery_item_id, galleryPhotoId,
    "The profile owner must see the same relationship photo");

  // The governing participant has a control for their own gallery; the
  // Sub/Slave has no corresponding control.
  await pageB.locator("#tab-profile").click();
  await pageB.locator("#privateGallerySharing").waitFor({ state: "visible", timeout: 15000 });
  const slaveGalleryToggle = pageB.locator('#privateGallerySharing input[aria-label^="Del mit galleri med"]');
  await slaveGalleryToggle.waitFor({ state: "detached", timeout: 15000 });

  await pageA.locator("#tab-profile").click();
  await pageA.locator("#privateGallerySharing").waitFor({ state: "visible", timeout: 15000 });
  const governingGalleryToggleAfterReload = pageA.locator('#privateGallerySharing input[aria-label^="Del mit galleri med"]');
  await governingGalleryToggleAfterReload.waitFor({ state: "visible", timeout: 15000 });
  assert.equal(await governingGalleryToggleAfterReload.count(), 1,
    "The governing participant must see exactly one control for their own gallery");
  assert.equal(await governingGalleryToggleAfterReload.isChecked(), false,
    "The governing participant's own gallery remains unshared after revocation");
  await pageA.reload({ waitUntil: "domcontentloaded" });
  await openDynamic(pageA);
  await pageA.locator(".relationship-private-photo-image").waitFor({ state: "visible", timeout: 20000 });
  const retainedPhoto = await pageA.evaluate(async ({ relationshipId, path }) => {
    const client = window.dominusSupabase;
    const { data, error } = await client.rpc("get_my_relationship_private_profile_photo", {
      p_relationship_id: relationshipId
    });
    if (error) throw error;
    const download = await client.storage.from("private-galleries").download(path);
    return { selected: data?.object_path === path, downloaded: Boolean(download.data), downloadError: download.error?.message || null };
  }, { relationshipId, path: galleryPhotoPath });
  assert.equal(retainedPhoto.selected, true,
    "An explicitly selected relationship photo remains selected after general gallery sharing is withdrawn");
  assert.equal(retainedPhoto.downloaded, true,
    "Both participants retain access to the selected relationship photo only");

  await pageB.reload({ waitUntil: "domcontentloaded" });
  await openDynamic(pageB);
  await pageB.locator(".relationship-private-photo-image").waitFor({ state: "visible", timeout: 20000 });

  const declinedTitle = `E2E-afslag-${runId}`;
  await pageA.locator(".task-plan-title").fill(declinedTitle);
  await pageA.locator(".task-plan-description").fill("Frivillig testopgave. Færdigkriterium: modtageren tager stilling.");
  await pageA.getByRole("button", { name: "Send opgave til accept" }).click();
  // Wait for the sender UI to confirm the asynchronous insert before querying
  // the row; an immediate read can race the task creation request.
  await pageA.locator(".task-sent-list").getByText(declinedTitle, { exact: true })
    .waitFor({ state: "visible", timeout: 20000 });
  const declinedFixture = await pageA.evaluate(async titleValue => {
    const { data, error } = await window.dominusSupabase.from("relationship_tasks")
      .select("id,status").eq("title", titleValue).single();
    if (error) throw error;
    return data;
  }, declinedTitle);
  const declinedCard = pageB.locator(".task-inbox-card").filter({ hasText: declinedTitle });
  await declinedCard.waitFor({ state: "visible", timeout: 20000 });
  await declinedCard.getByRole("button", { name: "Afslå" }).click();
  await pageB.locator(".task-inbox-group").filter({ hasText: "Afsluttet" })
    .getByText(declinedTitle).waitFor({ timeout: 20000 });
  await pageA.locator(".task-sent-list").getByText("Afslået").waitFor({ timeout: 20000 });
  const declinedRow = await pageA.evaluate(async id => {
    const { data, error } = await window.dominusSupabase.from("relationship_tasks")
      .select("status").eq("id", id).single();
    if (error) throw error;
    return data;
  }, declinedFixture.id);
  assert.equal(declinedRow.status, "declined", "Recipient decline must persist in the database");

  // Activate both chat restrictions through a real accepted ruleset before
  // exercising the Sub/Slave's independent exit controls.
  const exitControlsRuleset = await pageA.evaluate(async relationshipId => {
    const client = window.dominusSupabase;
    const { data: userData, error: userError } = await client.auth.getUser();
    if (userError) throw userError;
    const { data: relationship, error: relationshipError } = await client.from("relationships")
      .select("initiator_id,invitee_id").eq("id", relationshipId).single();
    if (relationshipError) throw relationshipError;
    const assignedTo = relationship.initiator_id === userData.user.id
      ? relationship.invitee_id : relationship.initiator_id;
    const { data, error } = await client.from("relationship_rulesets").insert({
      relationship_id: relationshipId,
      version: 1,
      created_by: userData.user.id,
      assigned_to: assignedTo,
      title: "E2E exit-right controls",
      answers: {
        purpose: "Test independent exit rights under active chat controls",
        communication: "Both participants retain independent exit options",
        expectations: "No assumed obligations",
        boundaries: "Either participant can stop and withdraw consent",
        routines: "No mandatory routine",
        responsibilities: "Each participant controls their own account",
        privacy: "Private information stays private",
        checkins: "No required check-ins",
        review: "Review only by mutual agreement",
        stop_signal: "Either participant may end the relationship"
      },
      document: "DOMINUS browser test ruleset document. This fixture enables Skammekrog and permission-to-ask mode to test the Sub/Slave's exit rights.",
      status: "draft",
      mode: "remote",
      concrete_rules: {},
      hide_after_acceptance: false,
      questionnaire_answers: { remote_first_message: "Aftalt hilsen" },
      structured_rules: [{ id: "remote_first_message", category: "Første hilsen", label: "Første hilsen", value: "Aftalt hilsen", scope: "remote" }],
      control_settings: {
        points: { enabled: true, reset_period: "never", timezone: "Europe/Copenhagen", punishment_threshold: -10, reward_threshold: 100,
          punishments: ["skammekrog","write_list","extra_roulette","lower_message_limit","hide_online","lock_gallery","apology_letter","recovery_task"],
          rewards: ["extra_messages","gallery_access_offer","special_task"] },
        ask_permission: { enabled: true, request_expiry_hours: 24, cooldown_minutes: 60 }
      }
    }).select("id").single();
    if (error) throw error;
    const proposed = await client.from("relationship_rulesets").update({ status: "proposed" }).eq("id", data.id);
    if (proposed.error) throw proposed.error;
    return data.id;
  }, relationshipId);
  const acceptedExitControls = await pageB.evaluate(async rulesetId => {
    const { data, error } = await window.dominusSupabase.rpc("respond_relationship_ruleset", {
      target_ruleset_id: rulesetId, target_response: "accepted"
    });
    if (error) throw error;
    return data;
  }, exitControlsRuleset);
  assert.equal(acceptedExitControls, "accepted", "Sub/Slave must explicitly accept the ruleset that enables chat controls");
  const skammekrog = await pageA.evaluate(async relationshipId => {
    const { data, error } = await window.dominusSupabase.rpc("apply_relationship_point_action", {
      target_relationship_id: relationshipId,
      target_action_type: "punishment",
      target_action_code: "skammekrog",
      target_reason: "Automatisk to-bruger-test af exit-rettigheder",
      target_duration_minutes: 10,
      target_action_config: {}
    });
    if (error) throw error;
    return data;
  }, relationshipId);
  assert.ok(skammekrog, "Top can activate Skammekrog through the accepted control catalogue");
  const activeExitControls = await pageB.evaluate(async relationshipId => {
    const client = window.dominusSupabase;
    const { data: rel, error: relError } = await client.from("relationships")
      .select("submissive_silenced_until").eq("id", relationshipId).single();
    if (relError) throw relError;
    const { data: settings, error: settingsError } = await client.rpc("current_relationship_control_settings", {
      target_relationship_id: relationshipId
    });
    if (settingsError) throw settingsError;
    return { silenceActive: Date.parse(rel.submissive_silenced_until) > Date.now(), askEnabled: settings?.ask_permission?.enabled === true };
  }, relationshipId);
  assert.equal(activeExitControls.silenceActive, true, "Skammekrog silence must be active before Sub exit actions");
  assert.equal(activeExitControls.askEnabled, true, "Permission-to-ask mode must be enabled by the accepted ruleset");

  // Fixed-role Bund cannot activate or resume the Help safety pause.
  // Top can do both; the backend rejects Bund even if the UI is bypassed.
  await pageB.locator("#tab-help").click();
  await pageB.locator("#helpSafetyPauseList").waitFor({ state: "visible", timeout: 10000 });
  assert.equal(await pageB.locator("#helpSafetyPauseList").getByRole("button", { name: "Aktivér sikkerhedspause" }).count(), 0,
    "fixed-role Bund must not see the Help safety-pause activation button");
  const bundPauseAttempt = await pageB.evaluate(async id => {
    const { error } = await window.dominusSupabase.rpc("activate_relationship_safety_pause", { target_relationship_id: id });
    return error?.message || null;
  }, relationshipId);
  assert.match(bundPauseAttempt || "", /Only the assigned Top or a participant in an undecided relationship may activate a safety pause/,
    "fixed-role Bund must be denied Help safety-pause activation by the database");

  await pageA.locator("#tab-help").click();
  await pageA.locator("#helpSafetyPauseList").getByRole("button", { name: "Aktivér sikkerhedspause" }).waitFor({ state: "visible", timeout: 10000 });
  await pageA.locator("#helpSafetyPauseList").getByRole("button", { name: "Aktivér sikkerhedspause" }).click();
  await pageA.waitForFunction(async id => {
    const { data, error } = await window.dominusSupabase.from("relationships").select("status,safety_pause_by").eq("id", id).single();
    const { data: userData } = await window.dominusSupabase.auth.getUser();
    return !error && data?.status === "paused" && data?.safety_pause_by === userData.user?.id;
  }, relationshipId, { timeout: 15000 });

  await pageB.locator("#tab-dynamic").click();
  const safetyPausedCard = pageB.locator(`.relationship-card[data-relationship-id="${relationshipId}"]`);
  await pageB.waitForFunction(id => {
    const card = document.querySelector(`.relationship-card[data-relationship-id="${id}"]`);
    return Boolean(card && card.innerText.includes("SIKKERHEDSPAUSE"));
  }, relationshipId, { timeout: 10000 });
  await safetyPausedCard.waitFor({ state: "visible", timeout: 10000 });
  assert.ok((await safetyPausedCard.innerText()).includes("SIKKERHEDSPAUSE"),
    "DYNAMIC must distinguish the Help safety pause from ordinary pause: " + await safetyPausedCard.innerText());
  assert.equal(await safetyPausedCard.getByRole("button", { name: "Genoptag" }).count(), 0,
    "DYNAMIC must not offer a separate ordinary-pause resume control for a Help safety pause");

  await pageB.locator("#tab-help").click();
  await pageB.waitForFunction(() => document.querySelector("#helpSafetyPauseList")?.innerText.includes("Kun Top kan"), null, { timeout: 10000 });
  assert.equal(await pageB.locator("#helpSafetyPauseList").getByRole("button", { name: "Genoptag sikkerhedspause" }).count(), 0,
    "fixed-role Bund must not see the Help safety-pause resume button");
  const bundResumeAttempt = await pageB.evaluate(async id => {
    const { error } = await window.dominusSupabase.rpc("resume_relationship_safety_pause", { target_relationship_id: id });
    return error?.message || null;
  }, relationshipId);
  assert.match(bundResumeAttempt || "", /Only the assigned Top or a participant in an undecided relationship may resume a safety pause/,
    "fixed-role Bund must be denied Help safety-pause resumption by the database");

  await pageA.locator("#tab-help").click();
  await pageA.locator("#helpSafetyPauseList").getByRole("button", { name: "Genoptag sikkerhedspause" }).waitFor({ state: "visible", timeout: 10000 });
  await pageA.locator("#helpSafetyPauseList").getByRole("button", { name: "Genoptag sikkerhedspause" }).click();
  await pageA.waitForFunction(async id => {
    const { data, error } = await window.dominusSupabase.from("relationships").select("status,safety_pause_by").eq("id", id).single();
    return !error && data?.status === "active" && !data?.safety_pause_by;
  }, relationshipId, { timeout: 15000 });
  await pageB.locator("#tab-dynamic").click();

  // Ordinary role-governed pause remains unavailable to fixed-role Sub/Slave;
  // the separate safety pause above is intentionally available from Help.
  const subRelationshipCard = pageB.locator(".relationship-card").filter({ hasText: "E2E top" });
  await subRelationshipCard.waitFor({ state: "visible", timeout: 15000 });
  assert.equal(await subRelationshipCard.getByRole("button", { name: "Sæt på pause" }).count(), 0,
    "The fixed-role Bund must not be offered an ordinary pause action");
  await subRelationshipCard.getByRole("button", { name: "Afslut relation" })
    .waitFor({ state: "visible", timeout: 15000 });

  await pageB.locator("#tab-connect").click();
  const topPublicIdText = await pageA.locator("#profilePublicId").textContent();
  const topPublicId = topPublicIdText?.match(/DOM-[0-9A-F]{32}/i)?.[0];
  assert.ok(topPublicId, "Top must have a shareable DOMINUS ID for the reverse safety test");
  await pageB.locator(".connect-search-details").evaluate(node => { node.open = true; });
  await pageB.locator("#connectSearch").fill(topPublicId);
  await pageB.locator("#connectResultsCount")
    .getByText("1 profil fundet via DOMINUS-ID.", { exact: true })
    .waitFor({ state: "visible", timeout: 15000 });
  const topCard = pageB.locator("#profiles .discover-card").filter({ hasText: "E2E top" });
  await topCard.waitFor({ state: "visible", timeout: 15000 });
  await topCard.locator("details.discover-more").evaluate(node => { node.open = true; });
  await topCard.getByRole("button", { name: "Rapportér" }).click();
  await pageB.locator("#reportDialog").waitFor({ state: "visible", timeout: 10000 });
  await pageB.locator("#reportCategory").selectOption("other");
  await pageB.locator("#reportDetails").fill("Automatisk to-bruger-test: rapport fra Bund til Top under aktive begrænsninger.");
  await pageB.locator("#reportSubmit").click();
  await pageB.waitForFunction(
    () => document.querySelector("#connectStatus")?.textContent?.includes("Din rapport er sendt til gennemgang."),
    null, { timeout: 15000 }
  );
  pageB.once("dialog", dialog => dialog.accept());
  await topCard.getByRole("button", { name: "Bloker" }).click();
  await pageB.waitForFunction(async ({ topId, bottomId }) => {
    const { data, error } = await window.dominusSupabase.from("blocks")
      .select("blocker_id,blocked_id").eq("blocker_id", bottomId).eq("blocked_id", topId).maybeSingle();
    return !error && Boolean(data);
  }, { topId: ids[0], bottomId: ids[1] }, { timeout: 15000 });
  const revokedAfterBlock = await pageB.evaluate(async relationshipId => {
    const { data, error } = await window.dominusSupabase.rpc("can_access_relationship_content", {
      target_relationship_id: relationshipId
    });
    if (error) throw error;
    return data === false;
  }, relationshipId);
  assert.equal(revokedAfterBlock, true, "Blocking Top must revoke shared relationship content access");

  // Withdraw own profile consent after completing the safety report/block actions.
  // Once consent is withdrawn, exact-ID profile discovery must no longer resolve.
  await pageB.locator("#tab-profile").click();
  await pageB.locator("#withdrawProfileConsentBtn").waitFor({ state: "visible", timeout: 15000 });
  pageB.once("dialog", dialog => dialog.accept());
  await pageB.locator("#withdrawProfileConsentBtn").click();
  await pageB.waitForFunction(() =>
    document.querySelector("#profileEditorStatus")?.textContent?.includes("trukket tilbage"),
    null, { timeout: 15000 }
  ).catch(async () => {
    const state = await pageB.locator("#profileEditorStatus").textContent();
    if (!state?.toLowerCase().includes("samtykke")) throw new Error("Profile consent withdrawal did not complete: " + state);
  });
  const lookupAfterConsentWithdrawal = await pageB.evaluate(async publicId => {
    const { data, error } = await window.dominusSupabase.rpc("lookup_profile_by_public_id", {
      p_public_id: publicId
    });
    if (error) throw error;
    return Array.isArray(data) ? data.length : (data ? 1 : 0);
  }, topPublicId);
  assert.equal(lookupAfterConsentWithdrawal, 0,
    "Withdrawing profile consent must immediately disable exact DOMINUS-ID discovery");

  // Remove the block through the block owner's permitted DELETE path. This is
  // deliberately not an access reset: the durable relationship revocation
  // must continue to deny the old partner's gallery and selected photo.
  const removedBlockCount = await pageB.evaluate(async ({ topId, bottomId }) => {
    const { data, error } = await window.dominusSupabase.from("blocks")
      .delete().eq("blocker_id", bottomId).eq("blocked_id", topId)
      .select("blocker_id,blocked_id");
    if (error) throw error;
    return data?.length || 0;
  }, { topId: ids[0], bottomId: ids[1] });
  assert.equal(removedBlockCount, 1, "The blocker must be able to remove their own block");
  const accessAfterUnblock = await pageA.evaluate(async ({ relationshipId, photoId, objectPath }) => {
    const client = window.dominusSupabase;
    const { data: access, error: accessError } = await client.rpc("can_access_relationship_content", {
      target_relationship_id: relationshipId
    });
    const { data: storageAllowed, error: storageHelperError } = await client.rpc("can_read_private_gallery_object", {
      p_path: objectPath
    });
    const { data: photo, error: photoError } = await client.rpc("get_my_relationship_private_profile_photo", {
      p_relationship_id: relationshipId
    });
    const { data: galleryItem, error: galleryError } = await client.from("private_gallery_items")
      .select("id").eq("id", photoId).maybeSingle();
    return {
      access,
      accessError: accessError ? { code: accessError.code, message: accessError.message } : null,
      storageAllowed,
      storageHelperError: storageHelperError ? { code: storageHelperError.code, message: storageHelperError.message } : null,
      photoSelected: photo?.selected === true || Boolean(photo?.gallery_item_id),
      photoError: photoError ? { code: photoError.code, message: photoError.message } : null,
      galleryVisible: Boolean(galleryItem),
      galleryError: galleryError ? { code: galleryError.code, message: galleryError.message } : null
    };
  }, { relationshipId, photoId: galleryPhotoId, objectPath: galleryPhotoPath });
  assert.equal(accessAfterUnblock.access, false,
    "Unblocking must not restore shared relationship content access: " + JSON.stringify(accessAfterUnblock));
  assert.equal(accessAfterUnblock.storageAllowed, false,
    "The Storage authorization helper must continue denying the former partner: " + JSON.stringify(accessAfterUnblock));
  assert.ok(accessAfterUnblock.photoError,
    "Unblocking must not restore the selected relationship photo: " + JSON.stringify(accessAfterUnblock));
  assert.equal(accessAfterUnblock.galleryVisible, false,
    "Unblocking must not restore private gallery metadata access: " + JSON.stringify(accessAfterUnblock));

  // Use a fresh authenticated browser context and a no-store request so a
  // previously downloaded image in pageA cannot satisfy the post-unblock check.
  const freshContext = await browser.newContext({ storageState: await contextA.storageState() });
  try {
    const freshPage = await freshContext.newPage();
    await freshPage.goto(baseURL + "/#connect", { waitUntil: "domcontentloaded" });
    await freshPage.waitForFunction(async () => {
      const client = window.dominusSupabase;
      if (!client) return false;
      const { data, error } = await client.auth.getSession();
      return !error && Boolean(data.session?.user?.id);
    }, null, { timeout: 20000 });
    const freshStorageRead = await freshPage.evaluate(async objectPath => {
      const client = window.dominusSupabase;
      const { data, error } = await client.auth.getSession();
      if (error || !data.session?.access_token) throw error || new Error("Fresh browser session is missing");
      const encodedPath = objectPath.split("/").map(encodeURIComponent).join("/");
      const response = await fetch(
        client.supabaseUrl + "/storage/v1/object/authenticated/private-galleries/" +
          encodedPath + "?cacheBust=" + encodeURIComponent(crypto.randomUUID()),
        {
          method: "GET",
          cache: "no-store",
          headers: {
            apikey: client.supabaseKey,
            Authorization: "Bearer " + data.session.access_token
          }
        }
      );
      return { ok: response.ok, status: response.status };
    }, galleryPhotoPath);
    assert.equal(freshStorageRead.ok, false,
      "A fresh authenticated session must not download the former partner's private image after unblock: " +
      JSON.stringify({ accessAfterUnblock, freshStorageRead }));
  } finally {
    await freshContext.close();
  }

  // The control must remain active through consent withdrawal, report and block.
  const silenceDuringExitActions = await pageB.evaluate(async relationshipId => {
    const { data, error } = await window.dominusSupabase.from("relationships")
      .select("submissive_silenced_until,status").eq("id", relationshipId).single();
    if (error) throw error;
    return data.status === "active" && Date.parse(data.submissive_silenced_until) > Date.now();
  }, relationshipId);
  assert.equal(silenceDuringExitActions, true,
    "Skammekrog silence remains active while Sub/Slave withdraws consent, reports and blocks Top");

  // Ending remains available through the actual relationship UI after blocking Top.
  await pageB.locator("#tab-dynamic").click();
  const blockedRelationshipCard = pageB.locator(".relationship-card").filter({ hasText: "E2E top" });
  await blockedRelationshipCard.waitFor({ state: "visible", timeout: 15000 });
  await pageB.evaluate(() => {
    const client = window.dominusSupabase;
    const originalRpc = client.rpc.bind(client);
    client.rpc = async (functionName, args, options) => {
      const result = await originalRpc(functionName, args, options);
      if (functionName === "end_relationship") {
        window.__dominusExitRpcTrace = {
          args,
          data: result.data,
          error: result.error ? {
            code: result.error.code,
            message: result.error.message,
            details: result.error.details,
            hint: result.error.hint
          } : null
        };
      }
      return result;
    };
  });
  pageB.once("dialog", dialog => dialog.accept());
  await blockedRelationshipCard.getByRole("button", { name: "Afslut relation" }).click();
  await pageB.waitForFunction(async id => {
    const { data, error } = await window.dominusSupabase.from("relationships")
      .select("status").eq("id", id).single();
    return !error && data?.status === "ended";
  }, relationshipId, { timeout: 15000 }).catch(async () => {
    const diagnostic = await pageB.evaluate(() => ({
      rpc: window.__dominusExitRpcTrace || null,
      status: document.getElementById("dynamicStatus")?.textContent || null
    }));
    throw new Error("Relationship exit UI did not persist. Diagnostic: " + JSON.stringify(diagnostic));
  });
  const endedBySub = await pageB.evaluate(async relationshipId => {
    const { data, error } = await window.dominusSupabase.from("relationships")
      .select("status").eq("id", relationshipId).single();
    if (error) throw error;
    return data.status;
  }, relationshipId);
  assert.equal(endedBySub, "ended",
    "Sub/Slave can end the relationship through the UI while silence is active, even after blocking Top. " +
    JSON.stringify(await pageB.evaluate(async relationshipId => {
      const { data, error } = await window.dominusSupabase.from("relationships")
        .select("status,ended_at,submissive_silenced_until").eq("id", relationshipId).single();
      return { rpc: window.__dominusExitRpcTrace || null, row: data || null,
        readError: error ? { code: error.code, message: error.message } : null };
    }, relationshipId)));
  // The gallery owner can delete their own private image after the relationship
  // has ended; this does not depend on partner permissions.
  const ownGalleryDelete = await pageB.evaluate(async ({ itemId, objectPath }) => {
    const client = window.dominusSupabase;
    const storage = await client.storage.from("private-galleries").remove([objectPath]);
    if (storage.error) throw storage.error;
    const removed = await client.from("private_gallery_items").delete().eq("id", itemId);
    if (removed.error) throw removed.error;
    const remaining = await client.from("private_gallery_items").select("id").eq("id", itemId);
    if (remaining.error) throw remaining.error;
    return remaining.data.length === 0;
  }, { itemId: galleryPhotoId, objectPath: galleryPhotoPath });
  assert.equal(ownGalleryDelete, true, "Gallery owner can delete their own image metadata and Storage object");

  console.log(JSON.stringify({
    result: "PASS",
    checks: [
      "two separate authenticated accounts",
      "standalone Help tab and shortcuts work without opening chat",
      "six-tab navigation fits a 390px mobile viewport without overlap",
      "direct Connect invitation and accepted relationship",
      "active relationship chat opens automatically for both participants",
      "a message sent by Top is delivered to Sub/Slave in realtime",
      "Top sees the online visibility control in the Control Room",
      "Sub/Slave sees no online visibility control in the Control Room",
      "Top can opt into relationship-scoped online presence",
      "Sub/Slave sees the opted-in Top online indicator but cannot publish their own",
      "withdrawing online visibility immediately removes the indicator",
      "Top can select private physical Roulette only in the in-person context",
      "private physical Roulette result and prerequisites remain creator-only",
      "Sub/Slave cannot read a private physical Roulette result",
      "a private physical Roulette proposal can be declined without consequence",
      "profile report submitted through the user-facing report dialog",
      "private boundary draft remains hidden from the partner",
      "activated boundary lists are visible to both participants in both directions",
      "withdrawing boundary consent immediately removes the shared list from the partner view",
      "Top creates task through the control-room UI",
      "Bund receives task through the inbox in realtime",
      "Bund accepts and Top sees the state change in realtime",
      "Bund saves a response note",
      "Bund completes the task and Top sees completion in realtime",
      "Bund declines a separate proposal and Top sees the decline in realtime",
      "accepted ruleset enabled permission-to-ask mode and active Skammekrog silence",
      "fixed-role Sub/Slave cannot use ordinary role-governed pause",
      "either participant can initiate the independent Help safety pause",
      "DYNAMIC distinguishes safety pause and does not offer unilateral resume",
      "a safety pause requires the other participant to confirm resumption",
      "the requester can withdraw a pending resumption request",
      "Sub/Slave can withdraw consent, report Top, block Top and end the active relationship under Skammekrog",
      "blocking revokes shared relationship content while the silence timer remains active",
      "unblocking does not restore relationship photo, gallery metadata or private Storage access",
      "gallery owner can delete their own private image and Storage object",
      "database records status, response note and system timestamps",
      "Sub/Slave uploads a private gallery photo",
      "Top selects the image from the partner gallery in the control room",
      "both relationship participants can see the relationship-only profile photo",
      "the selected photo remains available after general gallery sharing is withdrawn"
    ]
  }, null, 2));
} finally {
  if (relationshipId || taskId || galleryPhotoId) {
    try {
      await pageA.evaluate(async ({ relationshipId, taskId, galleryPhotoId, galleryPhotoPath }) => {
        const client = window.dominusSupabase;
        if (taskId) await client.from("relationship_tasks").delete().eq("id", taskId);
        if (relationshipId) await client.from("relationships").update({ status: "ended" }).eq("id", relationshipId);
      }, { relationshipId, taskId });
      if (galleryPhotoId && galleryPhotoPath) {
        await pageB.evaluate(async ({ galleryPhotoId, galleryPhotoPath }) => {
          const client = window.dominusSupabase;
          await client.storage.from("private-galleries").remove([galleryPhotoPath]);
          await client.from("private_gallery_items").delete().eq("id", galleryPhotoId);
        }, { galleryPhotoId, galleryPhotoPath });
      }
      if (topGalleryPhotoId && topGalleryPhotoPath) {
        await pageA.evaluate(async ({ topGalleryPhotoId, topGalleryPhotoPath }) => {
          const client = window.dominusSupabase;
          await client.storage.from("private-galleries").remove([topGalleryPhotoPath]);
          await client.from("private_gallery_items").delete().eq("id", topGalleryPhotoId);
        }, { topGalleryPhotoId, topGalleryPhotoPath });
      }
    } catch (error) {
      console.error("E2E cleanup warning:", error?.message || error);
    }
  }
  await contextA.close();
  await contextB.close();
  await browser.close();
}
