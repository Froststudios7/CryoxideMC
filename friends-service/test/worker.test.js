import { test } from "node:test";
import assert from "node:assert/strict";
import { Hub, sign, verify, cleanServer, cleanText } from "../src/worker.js";

test("session tokens check out, and tampered ones don't", async () => {
  const t = await sign("s3cret", { u: "a".repeat(32), n: "Steve", e: Math.floor(Date.now() / 1000) + 60 });
  assert.equal((await verify("s3cret", t)).n, "Steve");
  assert.equal(await verify("other", t), null);
  assert.equal(await verify("s3cret", t.slice(0, -2) + "xx"), null);
  const old = await sign("s3cret", { u: "a".repeat(32), n: "Steve", e: 1 });
  assert.equal(await verify("s3cret", old), null);
});

test("only joinable servers are shared", () => {
  assert.equal(cleanServer("Play.Example.com:25565"), "play.example.com:25565");
  assert.equal(cleanServer("localhost"), null);
  assert.equal(cleanServer("192.168.1.4"), null);
  assert.equal(cleanServer("10.0.0.2:25565"), null);
  assert.equal(cleanServer("evil server"), null);
});

test("messages are one clean line of at most 256 characters", () => {
  assert.equal(cleanText("  hi\nthere\u00a7c  "), "hi there c");
  assert.equal(cleanText(""), "");
  assert.equal(cleanText("x".repeat(300)).length, 256);
});

// Cloudflare drops a Durable Object's memory after a few quiet seconds and builds it again
// for the next request. Here every request gets a new Hub on the same storage, as if that
// happened each time.
const ANNA = "a".repeat(32);
const BEN = "b".repeat(32);

function service() {
  const stored = new Map();
  let writes = 0;
  const storage = {
    async get(key) {
      if (!Array.isArray(key)) return structuredClone(stored.get(key));
      if (key.length > 128) throw new RangeError("Maximum number of keys is 128.");
      return new Map(key.filter((k) => stored.has(k)).map((k) => [k, structuredClone(stored.get(k))]));
    },
    async put(key, value) {
      writes++;
      stored.set(key, structuredClone(value));
    },
    async delete(key) {
      writes++;
      return stored.delete(key);
    },
  };
  const call = async (uuid, path, body = {}) => {
    const response = await new Hub({ storage }, {}).fetch(
      new Request(`https://hub${path}`, {
        method: "POST",
        headers: { "x-uuid": uuid, "x-name": uuid === ANNA ? "Anna" : "Ben" },
        body: JSON.stringify(body),
      }),
    );
    return response.json();
  };
  stored.set(`f:${ANNA}`, [BEN]);
  stored.set(`f:${BEN}`, [ANNA]);
  return { stored, call, writes: () => writes };
}

test("a message waits for the friend when the service restarts, until they've seen it", async () => {
  const { stored, call } = service();
  await call(ANNA, "/message", { uuid: BEN, text: "hi" });
  await call(ANNA, "/message", { uuid: BEN, text: "are you there?" });
  const { messages } = await call(BEN, "/state");
  assert.deepEqual(messages.map((m) => `${m.name}: ${m.text}`), ["Anna: hi", "Anna: are you there?"]);
  const left = await call(BEN, "/messages/clear", { ids: [messages[0].id] });
  assert.deepEqual(left.messages.map((m) => m.text), ["are you there?"]);
  await call(BEN, "/messages/clear");
  assert.deepEqual((await call(BEN, "/state")).messages, []);
  assert.equal(stored.has(`m:${BEN}`), false);
});

test("who's online outlives a restart, and ends when the heartbeats do", async (t) => {
  t.mock.timers.enable({ apis: ["Date"], now: 1_800_000_000_000 });
  const { call } = service();
  await call(ANNA, "/presence", { status: "server", server: "play.example.com", share: true });
  const [anna] = (await call(BEN, "/state")).friends;
  assert.equal(anna.online, true);
  assert.equal(anna.server, "play.example.com");
  await call(ANNA, "/presence", { status: "server", server: "play.example.com", share: false });
  assert.equal((await call(BEN, "/state")).friends[0].server, null);
  t.mock.timers.tick(151_000);
  assert.equal((await call(BEN, "/state")).friends[0].online, false);
});

test("an invite outlives a restart, until it's cleared", async () => {
  const { call } = service();
  await call(ANNA, "/invite", { uuid: BEN, server: "play.example.com" });
  const { invites } = await call(BEN, "/state");
  assert.equal(invites[0].server, "play.example.com");
  assert.deepEqual((await call(BEN, "/invites/clear", { id: invites[0].id })).invites, []);
});

test("polling writes nothing to storage", async () => {
  const { call, writes } = service();
  await call(BEN, "/state");
  await call(BEN, "/messages/clear");
  await call(BEN, "/invites/clear");
  assert.equal(writes(), 0);
});

test("a full friends list still loads", async () => {
  const { stored, call } = service();
  stored.set(`f:${ANNA}`, Array.from({ length: 200 }, (_, i) => i.toString(16).padStart(32, "0")));
  assert.equal((await call(ANNA, "/state")).friends?.length, 200);
});

test("messages and invites that ran out are deleted, not delivered", async (t) => {
  t.mock.timers.enable({ apis: ["Date"], now: 1_800_000_000_000 });
  const { stored, call } = service();
  await call(ANNA, "/message", { uuid: BEN, text: "hi" });
  await call(ANNA, "/invite", { uuid: BEN, server: "play.example.com" });
  t.mock.timers.tick(25 * 60 * 60 * 1000);
  const state = await call(BEN, "/state");
  assert.deepEqual([state.messages, state.invites], [[], []]);
  assert.equal(stored.has(`m:${BEN}`) || stored.has(`i:${BEN}`), false);
});
