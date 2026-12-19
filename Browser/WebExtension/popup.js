"use strict";
const l = idiaLabel;
const $ = id => document.getElementById(id);
document.documentElement.lang = idiaLanguage;
$("heading").textContent = l("本机连接", "Local connection", "本機連線");
$("version").textContent = idiaAPI.runtime.getManifest().version;
$("pageHeading").textContent = l("当前网页", "Current page", "目前網頁");
$("check").textContent = l("检查连接", "Check connection", "檢查連線");
$("custom").textContent = l("本次会话的自定义词", "Private terms for this session", "本次工作階段的自訂詞");
$("adviceText").textContent = l("本次会话开启输入提醒", "Warn while typing this session", "本次工作階段開啟輸入提醒");
$("hint").textContent = l("每行一个，最多 32 个，浏览器退出后清除。", "One per line, up to 32. Cleared when the browser quits.", "每行一個，最多 32 個，瀏覽器退出後清除。");
$("save").textContent = l("保存并检查", "Save and check", "儲存並檢查");
$("scope").textContent = l("在已授权的 AI 网页上自动审查可识别的发送和附件操作。输入提醒可单独开启。", "Recognized sends and attachments are reviewed automatically on permitted AI sites. Typing alerts are optional.", "在已授權的 AI 網頁上自動審查可識別的傳送和附件操作。輸入提醒可單獨開啟。");
async function checkPage() {
  const status = $("pageStatus");
  status.dataset.active = "false";
  status.textContent = l("正在检查…", "Checking…", "正在檢查…");
  try {
    const [tab] = await idiaAPI.tabs.query({active:true, currentWindow:true});
    if (!Number.isInteger(tab?.id)) throw new Error();
    const result = await idiaAPI.tabs.sendMessage(tab.id, {action:"guardStatus"}, {frameId:0});
    if (result?.listening !== true || typeof result.editor !== "boolean") throw new Error();
    status.dataset.active = String(result.editor);
    status.textContent = result.editor
      ? l("审查已加载，已识别输入框。", "Review loaded. Editor detected.", "審查已載入，已識別輸入框。")
      : l("审查已加载，尚未识别输入框。", "Review loaded. No editor detected yet.", "審查已載入，尚未識別輸入框。");
  } catch {
    status.textContent = l("未确认审查已加载。请检查网站权限并刷新聊天页面。", "Review not confirmed. Check site access and reload the chat.", "未確認審查已載入。請檢查網站權限並重新整理聊天頁面。");
  }
}
async function check() {
  const pageCheck = checkPage();
  $("status").textContent = l("正在连接…", "Checking…", "正在連線…");
  $("check").disabled = true;
  try {
    const result = await idiaAPI.runtime.sendMessage({action: "ping"});
    if (result?.ok !== true || result.version !== "2.0.0") throw new Error();
    $("status").dataset.ok = "true";
    $("status").textContent = l("已连接 · " + result.rules + " 个自定义词", "Connected · " + result.rules + " custom terms", "已連線 · " + result.rules + " 個自訂詞");
  } catch {
    $("status").dataset.ok = "false";
    $("status").textContent = l("连接失败。请在 IDIA 中重新配置此浏览器。", "Unavailable. Repeat browser setup in IDIA.", "連線失敗。請在 IDIA 中重新設定此瀏覽器。");
  } finally { await pageCheck; $("check").disabled = false; }
}
$("check").onclick = check;
$("save").onclick = async () => {
  const terms = [...new Set($("terms").value.split(/\r?\n/).map(v => v.trim()).filter(Boolean))];
  try {
    if (terms.length > 32 || terms.some(v => v.length > 160)) throw new Error();
    await idiaAPI.storage.session.set({terms});
    await check();
  } catch {
    $("status").dataset.ok = "false";
    $("status").textContent = l("无法保存。每个词最多 160 个字符。", "Save failed. Up to 160 characters per term.", "無法儲存。每個詞最多 160 個字元。");
  }
};
if (idiaAPI.storage?.session) {
  idiaAPI.storage.session.get(["terms","advice"]).then(v => {
    $("terms").value = (v.terms ?? []).join("\n");
    $("advice").checked = v.advice === true;
  });
  $("advice").onchange = async () => {
    try { await idiaAPI.storage.session.set({advice:$("advice").checked}); }
    catch { $("advice").checked = false; }
  };
} else $("group").hidden = $("adviceRow").hidden = true;
check();
