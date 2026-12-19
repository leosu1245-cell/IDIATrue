"use strict";
const api = globalThis.browser ?? globalThis.chrome;
const manifest = api.runtime.getManifest();
const allowed = new Set(manifest.content_scripts[0].matches.map(pattern => new URL(pattern).origin));
const safari = api.runtime.getURL("").startsWith("safari-web-extension:");
const nativeHost = "cc.idia.iora.review";

// An unprivileged page never gets an API to query the scanner or read local files.
function request(message, sender) {
  if (sender?.id !== api.runtime.id || !sender?.url) return false;
  if (sender.url === api.runtime.getURL("popup.html")) return message?.action === "ping";
  if (sender.frameId !== 0 || !["text", "scan", "protect", "advice"].includes(message?.action)) return false;
  try {
    const source = new URL(sender.url);
    return source.protocol === "https:" && allowed.has(source.origin)
        && (!sender.origin || sender.origin === source.origin);
  } catch { return false; }
}

function nativeRequest(message) {
  if (safari) return api.runtime.sendNativeMessage("cc.idia.iora.mac", message);
  return new Promise((resolve, reject) => {
    const port = api.runtime.connectNative(nativeHost);
    const chunks = [];
    let total = 0;
    let done = false;
    const timeout = setTimeout(() => finish(null), 75000);
    function finish(reply) {
      if (done) return;
      done = true;
      clearTimeout(timeout);
      try { port.disconnect(); } catch {}
      if (reply) resolve(reply);
      else reject(new Error("Connection closed"));
    }
    port.onDisconnect.addListener(() => {
      void api.runtime.lastError;
      finish(null);
    });
    port.onMessage.addListener(reply => {
      try {
        if (typeof reply?.chunk !== "string") return finish(chunks.length ? null : reply);
        const raw = atob(reply.chunk);
        total += raw.length;
        if (total > 24 * 1024 * 1024 || typeof reply.done !== "boolean") return finish(null);
        chunks.push(Uint8Array.from(raw, c => c.charCodeAt(0)));
        if (!reply.done) return;
        const data = new Uint8Array(total);
        let p = 0;
        for (const part of chunks) { data.set(part, p); p += part.length; }
        finish(JSON.parse(new TextDecoder("utf-8", {fatal: true}).decode(data)));
      } catch { finish(null); }
    });
    port.postMessage(message);
  });
}

api.runtime.onMessage.addListener((message, sender, reply) => {
  if (!request(message, sender)) return false;
  (async () => {
    try {
      const session = await api.storage?.session?.get(["terms","advice"]);
      if (message.action === "advice") {
        reply({ok:true, enabled:session?.advice === true});
        return;
      }
      const result = await nativeRequest({...message, sessionTerms: session?.terms ?? []});
      if (typeof result?.ok !== "boolean") throw new Error("Invalid response");
      reply(result);
    } catch { reply({ok: false, code: "connection"}); }
  })();
  return true;
});
