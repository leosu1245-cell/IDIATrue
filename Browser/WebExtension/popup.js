"use strict";
const l = idiaLabel;
const $ = id => document.getElementById(id);
document.documentElement.lang = idiaLanguage;
$("pageHeading").textContent = l("当前网页", "Current page", "目前網頁");
$("heading").textContent = l("这台 Mac", "This Mac", "這台 Mac");
$("check").textContent = l("重新检查", "Check again", "重新檢查");
$("custom").textContent = l("添加要隐藏的词", "Add words to hide", "新增要隱藏的詞");
$("adviceText").textContent = l("输入时也提醒我", "Also warn me as I type", "輸入時也提醒我");
$("session").textContent = l("退出浏览器后，这里的提醒设置和自定义词会清除。", "Quitting the browser clears these alerts and words.", "結束瀏覽器後，這裡的提醒設定和自訂詞會清除。");
$("hint").textContent = l("每行一个，最多 32 个。", "One per line, up to 32.", "每行一個，最多 32 個。");
$("save").textContent = l("保存并检查", "Save and check", "儲存並檢查");

async function checkPage() {
  const status = $("pageStatus");
  delete status.dataset.active;
  status.textContent = l("正在检查…", "Checking…", "正在檢查…");
  $("pageHelp").textContent = "";
  try {
    const [tab] = await idiaAPI.tabs.query({active:true, currentWindow:true});
    if (!Number.isInteger(tab?.id)) throw new Error();
    const result = await idiaAPI.tabs.sendMessage(tab.id, {action:"guardStatus"}, {frameId:0});
    if (result?.listening !== true || typeof result.editor !== "boolean") throw new Error();
    status.dataset.active = String(result.editor);
    status.textContent = result.editor
      ? l("已找到输入框", "Chat box detected", "已找到輸入框")
      : l("未找到输入框", "No chat box detected", "未找到輸入框");
    if (!result.editor) {
      $("pageHelp").textContent = l("打开一段对话，等输入框出现后再检查。", "Open a chat and check again when the chat box appears.", "開啟一段對話，等輸入框出現後再檢查。");
    }
  } catch {
    status.dataset.active = "false";
    status.textContent = l("尚未确认", "Unconfirmed", "尚未確認");
    $("pageHelp").textContent = l("未确认审查已加载。请在支持的聊天网站允许 IORA 访问，然后刷新网页。", "Page review is unconfirmed. Allow IORA on a supported chat site and reload the page.", "未確認審查已載入。請在支援的聊天網站允許 IORA 存取，然後重新整理網頁。");
  }
}

async function check() {
  const pageCheck = checkPage();
  delete $("status").dataset.ok;
  $("status").textContent = l("正在连接…", "Connecting…", "正在連線…");
  $("scope").textContent = $("count").textContent = "";
  $("check").disabled = $("save").disabled = true;
  try {
    const result = await idiaAPI.runtime.sendMessage({action:"ping"});
    // This is the native messaging protocol version, independent of the app release.
    if (result?.ok !== true || result.version !== "2.0.0") throw new Error();
    $("status").dataset.ok = "true";
    $("status").textContent = l("已连接", "Connected", "已連線");
    if (Number.isInteger(result.rules)) {
      $("count").textContent = l("已启用 " + result.rules + " 个自定义词。", "Active custom terms: " + result.rules + ".", "已啟用 " + result.rules + " 個自訂詞。");
    }
  } catch {
    $("status").dataset.ok = "false";
    $("status").textContent = l("未连接", "Not connected", "未連線");
    $("scope").textContent = l("请打开 Mac 上的 IORA，按「浏览器保护」里的步骤重新设置。", "Open IORA on your Mac and repeat the browser setup steps.", "請開啟 Mac 上的 IORA，依「瀏覽器保護」的步驟重新設定。");
  } finally {
    await pageCheck;
    if ($("status").dataset.ok === "true" && $("pageStatus").dataset.active === "true") {
      $("scope").textContent = l("分享前，IORA 会自动检查可识别的消息和附件。", "IORA checks supported messages and attachments before you share them.", "分享前，IORA 會自動檢查可辨識的訊息與附件。");
    }
    $("check").disabled = $("save").disabled = false;
  }
}

function feedback(saved, message) {
  $("feedback").dataset.saved = String(saved);
  $("feedback").textContent = message;
}
$("check").onclick = check;
$("save").onclick = async () => {
  const terms = [...new Set($("terms").value.split(/\r?\n/).map(v => v.trim()).filter(Boolean))];
  if (terms.length > 32 || terms.some(v => v.length > 160)) {
    feedback(false, l("最多 32 个词，每个词最多 160 个字符。", "Use up to 32 terms, each up to 160 characters.", "最多 32 個詞，每個詞最多 160 個字元。"));
    return;
  }
  try {
    await idiaAPI.storage.session.set({terms});
    feedback(true, l("已保存。", "Saved.", "已儲存。"));
    await check();
  } catch {
    feedback(false, l("未能保存，请再试一次。", "Couldn’t save. Try again.", "未能儲存，請再試一次。"));
  }
};
$("terms").oninput = () => { $("feedback").textContent = ""; };
if (idiaAPI.storage?.session) {
  idiaAPI.storage.session.get(["terms","advice"]).then(v => {
    $("terms").value = (v.terms ?? []).join("\n");
    $("advice").checked = v.advice === true;
  }).catch(() => { $("options").hidden = true; });
  $("advice").onchange = async () => {
    const advice = $("advice").checked;
    try { await idiaAPI.storage.session.set({advice}); }
    catch {
      $("advice").checked = !advice;
      feedback(false, l("未能更改提醒设置，请再试一次。", "Couldn’t change alerts. Try again.", "未能更改提醒設定，請再試一次。"));
    }
  };
} else $("options").hidden = true;
check();
