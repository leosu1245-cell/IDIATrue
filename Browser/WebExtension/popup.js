"use strict";
const l = idiaLabel;
const $ = id => document.getElementById(id);
document.documentElement.lang = idiaLanguage;
$("heading").textContent = l("本机连接", "Local connection", "本機連線");
$("check").textContent = l("检查连接", "Check connection", "檢查連線");
$("custom").textContent = l("本次会话的自定义词", "Private terms for this session", "本次工作階段的自訂詞");
$("adviceText").textContent = l("本次会话开启输入提醒", "Warn while typing this session", "本次工作階段開啟輸入提醒");
$("hint").textContent = l("每行一个，最多 32 个，浏览器退出后清除。", "One per line, up to 32. Cleared when the browser quits.", "每行一個，最多 32 個，瀏覽器退出後清除。");
$("save").textContent = l("保存并检查", "Save and check", "儲存並檢查");
$("scope").textContent = l("复查支持的 AI 网页草稿和附件。连接成功后，请刷新页面，用虚构内容测试。", "Reviews supported AI drafts and attachments. Reload the tab and test with fictional content.", "複查支援的 AI 網頁草稿和附件。連線成功後，請重新整理頁面，用虛構內容測試。");
async function check() {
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
  } finally { $("check").disabled = false; }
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
