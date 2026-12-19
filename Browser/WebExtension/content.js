(() => {
  "use strict";
  const l = idiaLabel;
  const editorSelector = [
    "#prompt-textarea", "#chat-input", "textarea:not([readonly]):not([disabled])",
    '[contenteditable=true][role=textbox]', '[contenteditable=true].ProseMirror',
    'rich-textarea [contenteditable=true]', '[contenteditable=true][data-slate-editor]',
    '[contenteditable=true][data-lexical-editor]', '[contenteditable=true][aria-placeholder]',
    '[contenteditable=true][data-placeholder]', '[contenteditable=true].tiptap',
    '[contenteditable=true][data-testid="chat-input"]', '[contenteditable=true][data-testid="composer"]',
    'form [contenteditable=true]', '[contenteditable="plaintext-only"][role=textbox]',
    'form [contenteditable="plaintext-only"]', '[contenteditable=""][role=textbox]'
  ].join(",");
  const sendSelector = [
    '[data-testid="send-button"]', '[data-testid="composer-send-button"]',
    '#composer-submit-button', 'button.send-button', 'button[type=submit]',
    '[data-testid="send_message_button"]', '[aria-label^="Send" i]', '[aria-label^="Submit" i]',
    '[aria-label^="发送"]', '[aria-label^="傳送"]', '[aria-label^="發送"]', '[title="发送"]',
    '[aria-label^="提交"]', '[title^="Send message" i]', '[title^="Submit" i]',
    '[data-testid="send-message-button"]', '[data-testid="send-message"]',
    '[data-testid="submit-button"]', '[data-testid*="send-button"]'
  ].join(",");
  const trustedEvents = new WeakSet();
  const approved = new WeakMap();
  const kinds = {
    email:l("电子邮箱","Email","電子郵件"), phone:l("电话","Phone","電話"), ssn:l("社会安全号码","SSN","社會安全號碼"),
    id:l("身份证","ID number","身分證"), card:l("银行卡","Card","銀行卡"), ip:"IP",
    secret:l("凭据","Secret","憑證"), custom:l("自定义词","Private term","自訂詞")
  };
  const failure = {
    connection: l("无法连接到 IDIA。请检查扩展连接。","Cannot reach IDIA. Check the extension connection.","無法連線到 IDIA。請檢查擴充功能連線。"),
    changed: l("内容或规则已改变，请重试。","The content or rules changed. Try again.","內容或規則已變更，請重試。"),
    ambiguous: l("无法确定发送哪个草稿，请在目标输入框中按回车键。","More than one draft is visible. Press Enter in the intended editor.","無法確定要傳送哪份草稿，請在目標輸入框中按 Enter。"),
    format: l("请在 IDIA 中手动检查该文件。","Review this file manually in IDIA.","請在 IDIA 中手動檢查此檔案。"),
    size: l("内容超出浏览器限制。请在 IDIA 中处理。","Browser limit exceeded. Review in IDIA.","內容超出瀏覽器限制。請在 IDIA 中處理。"),
    recoveryKey: l("请先在 IDIA 的“浏览器保护”中重新准备扩展，再试一次。","Run extension setup again in IDIA’s Browser protection, then retry.","請先在 IDIA 的「瀏覽器保護」中重新準備擴充功能，再試一次。"),
    recoveryFormat: l("此格式无法附加恢复数据，请使用 IDIA 主应用。","Recovery is unavailable for this format. Use the IDIA app.","此格式無法附加復原資料，請使用 IDIA 主應用程式。"),
    blocked: l("无法完成检查或写回。请在 IDIA 中手动处理。","Review or writeback failed. Use the IDIA app.","無法完成檢查或寫回。請在 IDIA 中手動處理。")
  };
  const blocked = l("继续拦截","Keep blocked","保持攔截");
  const checking = l("正在本机检查…","Reviewing on this Mac…","正在本機檢查…");
  let busy = false, notification, timer, typing;

  function stop(e) { e.preventDefault(); e.stopImmediatePropagation(); }
  function sendEvent(target, event) { trustedEvents.add(event); target.dispatchEvent(event); }
  function fail(code = "blocked") { throw new Error(code); }
  function read(el) { return el instanceof HTMLTextAreaElement ? el.value : el.innerText; }
  function editor(target) {
    const field = target?.closest?.(editorSelector);
    if (!field || field.closest('[aria-hidden=true], [aria-disabled=true], [role=search], [role=searchbox], [type=password], [inert], [hidden], [autocomplete*="password" i], [autocomplete="one-time-code"]')) return;
    if (field instanceof HTMLTextAreaElement && (field.readOnly || field.disabled)) return;
    if (field instanceof HTMLTextAreaElement || field.isContentEditable) return field;
  }
  function visibleEditors(scope) {
    return [...scope.querySelectorAll(editorSelector)].filter(el => {
      if (!editor(el) || !el.getClientRects().length) return false;
      const css = getComputedStyle(el);
      return css.visibility === "visible" && css.opacity !== "0";
    });
  }
  function sendFromControl(event, control) {
    const scope = control.form || control.closest("form") || document;
    const candidates = visibleEditors(scope);
    if (!candidates.length) return;
    if (candidates.length === 1) return sendAttempt(event, candidates[0]);
    // Never review one editor and let a different editor's button send. A narrowly
    // scoped composer may be unambiguous even when several conversations are open.
    const composer = control.closest('[data-testid="composer"],[data-testid="chat-input-container"],[role="group"]');
    const nearby = composer && candidates.filter(el => composer.contains(el));
    if (nearby?.length === 1) return sendAttempt(event, nearby[0]);
    stop(event);
    if (!busy) notify(failure.ambiguous);
    return false;
  }
  function snapshotValid(el, text, url) {
    if (!el?.isConnected || text !== read(el) || location.href !== url) fail("changed");
  }
  function write(el, value) {
    el.focus();
    if (el instanceof HTMLTextAreaElement) {
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value").set.call(el, value);
      sendEvent(el, new InputEvent("input", {bubbles:true, inputType:"insertReplacementText", data:value}));
    } else {
      const selection = getSelection();
      const range = document.createRange();
      range.selectNodeContents(el);
      selection.removeAllRanges();
      selection.addRange(range);
      // Keep the editor's own change pipeline and undo stack when available.
      if (!document.execCommand("insertText", false, value)) {
        el.innerText = value;
        sendEvent(el, new InputEvent("input", {bubbles:true, inputType:"insertReplacementText", data:value}));
      }
    }
    if (read(el) !== value) fail();
  }
  async function call(message) {
    let response, timeout;
    try {
      response = await Promise.race([
        idiaAPI.runtime.sendMessage(message),
        new Promise((_, reject) => { timeout = setTimeout(() => reject(new Error()), 80000); })
      ]);
    } catch { fail("connection"); }
    finally { clearTimeout(timeout); }
    if (response?.ok !== true) fail(response?.code || "blocked");
    if (message.action === "protect") {
      if (!response.data || !/^[a-z]{2,5}$/.test(response.ext)) fail();
      if (message.recovery && response.recoveryIncluded !== true) fail("recoveryKey");
    } else {
      if (!Array.isArray(response.findings) || response.findings.length > 1500) fail();
      let end = 0;
      for (const row of response.findings) {
        if (!Number.isSafeInteger(row.start) || row.start < end || !Number.isSafeInteger(row.length) ||
            row.length < 1 || typeof row.value !== "string" || !row.token || typeof row.token !== "string" ||
            !Object.hasOwn(kinds, row.kind)) fail();
        end = row.start + row.length;
        if (message.action === "text" && (end > message.text.length ||
            !message.text.slice(row.start, end).startsWith(row.value.replace(/…$/, "")))) fail();
      }
      if (message.action === "scan" && (!response.digest || !Array.isArray(response.warnings))) fail();
    }
    return response;
  }

  const style = [
    ":host{all:initial!important;color-scheme:light dark!important}",
    "*{box-sizing:border-box;font:14px/1.5 -apple-system,BlinkMacSystemFont,sans-serif}",
    "dialog,.notice{--paper:#fff;--edge:#e1e4f0;--ink:#13316f;--soft:#54617c;--tint:#f4f5fc;--warn:#963754;",
    "color:var(--ink);background:var(--paper);border:1px solid var(--edge);border-radius:20px;padding:22px;box-shadow:0 16px 64px #142b5e24}",
    "dialog{width:min(488px,94vw);max-height:90vh;overflow:auto}",
    "dialog::backdrop{background:#121d3961;backdrop-filter:blur(3px)}",
    ".notice{position:fixed;bottom:24px;right:24px;max-width:min(365px,90vw);z-index:2147483647;border-radius:15px;padding:14px 18px}",
    ".brand{font-size:15px;font-weight:720;letter-spacing:.3px;color:#6d72b4;margin-bottom:12px}",
    "h2{font-size:20px;line-height:1.3;font-weight:680;margin:0 0 8px;overflow-wrap:anywhere}",
    "p{margin:5px 0 12px;color:var(--soft);overflow-wrap:anywhere}",
    ".rows{max-height:min(33vh,280px);overflow:auto;margin:14px 0;border:1px solid var(--edge);border-radius:12px}",
    "label{display:flex;align-items:center;padding:10px;gap:10px;cursor:pointer}label+label{border-top:1px solid var(--edge)}",
    "label:hover{background:var(--tint)}b{font-size:12px;font-weight:600;flex-shrink:0;color:var(--soft)}",
    "code,pre{font:13px/1.5 ui-monospace,monospace;overflow-wrap:anywhere;white-space:pre-wrap;margin:0}",
    "pre{max-height:16vh;overflow:auto;padding:12px;border-radius:10px;background:var(--tint)}",
    "input{accent-color:#565b9d;width:16px;height:16px;flex-shrink:0;cursor:pointer}",
    "footer{display:flex;justify-content:flex-end;gap:8px;flex-wrap:wrap;margin-top:17px}",
    "button{cursor:pointer;background:var(--paper);color:var(--ink);border:1px solid var(--edge);border-radius:9px;padding:8px 12px;font-weight:550}",
    "button:hover{filter:brightness(.92)}button:focus-visible,input:focus-visible{outline:3px solid #9399db;outline-offset:2px}",
    ".primary{background:#565b9d;color:#fff;border-color:transparent}.warning{color:var(--warn)}",
    "@media(prefers-color-scheme:dark){dialog,.notice{--paper:#1d2135;--edge:#3a435d;--ink:#f0f2ff;--soft:#bbc4dc;--tint:#292f4b;--warn:#ffb5ca}.brand{color:#b6bbff}}"
  ].join("");
  function node(parent, name, text, cls) {
    const item = document.createElement(name);
    if (text !== undefined) item.textContent = text;
    if (cls) item.className = cls;
    parent.append(item);
    return item;
  }
  function surface() {
    const host = document.createElement("div");
    const root = host.attachShadow({mode: "closed"});
    node(root, "style", style);
    document.documentElement.append(host);
    return {host,root};
  }
  function dismiss() { clearTimeout(timer); notification?.remove(); notification = null; }
  function notify(message, persistent = false) {
    dismiss();
    const {host, root} = surface();
    notification = host;
    const box = node(root, "div", "IDIA · " + message, "notice");
    box.setAttribute("role", "status");
    if (!persistent) timer = setTimeout(dismiss, 5500);
  }
  function replace(text, findings, selected) {
    for (const index of [...selected].sort((a,b) => b-a)) {
      const {start,length,token} = findings[index];
      text = text.slice(0,start) + token + text.slice(start + length);
    }
    return text;
  }
  function review({findings, warnings = [], recoverySupported}, {file, text}) {
    dismiss();
    const {host, root} = surface();
    const dialog = node(root, "dialog");
    node(dialog, "div", "IDIA  /  by IORA", "brand");
    const title = file ? file.name : l("发送前审查","Review before sharing","傳送前審查");
    node(dialog, "h2", title).id = "title";
    dialog.setAttribute("aria-labelledby", "title");
    const summary = findings.length ? l("勾选要隐藏的信息","Select what to hide","勾選要隱藏的資訊") + " · " + findings.length :
      l("没有匹配项，请自行核对。","No matches. Check the file yourself.","沒有符合項目，請自行核對。");
    node(dialog, "p", summary);
    const selected = new Set(findings.map((_,index) => index));
    const rows = findings.length && node(dialog,"div",undefined,"rows");
    for (const [index, row] of findings.entries()) {
      const label = node(rows, "label");
      const check = node(label, "input");
      check.type = "checkbox"; check.checked = true;
      node(label, "b", kinds[row.kind]);
      node(label, "code", row.value);
      check.onchange = () => {
        if (check.checked) selected.add(index); else selected.delete(index);
        update();
      };
    }
    for (const warning of warnings) node(dialog, "p", warning, "warning");
    const preview = !file && node(dialog, "pre");
    let recovery;
    if (file && recoverySupported === true) {
      const label = node(dialog,"label");
      recovery = node(label,"input");
      recovery.type = "checkbox";
      recovery.checked = false;
      node(label,"span",l("附加加密恢复数据","Include encrypted recovery data","附加加密復原資料"));
      const hint = node(dialog,"p",l("副本会包含完整的加密原件，仅可在原 Mac 上还原。","This adds an encrypted copy of the entire original, recoverable only on the original Mac.","副本會包含完整的加密原件，僅可在原 Mac 上還原。"));
      hint.hidden = true;
      recovery.onchange = () => { hint.hidden = !recovery.checked; update(); };
    } else if (file && recoverySupported === false) node(dialog,"p",failure.recoveryFormat);
    if (file) node(dialog, "p", l("确认后，网站可能立即上传附件。","The site may upload your attachment immediately.","確認後，網站可能立即上傳附件。"), "warning");
    const footer = node(dialog,"footer");
    const cancel = node(footer, "button", blocked);
    const original = node(footer, "button", l("使用原文","Use original","使用原文"), "warning");
    const protect = node(footer, "button", file ? l("生成副本并附加","Attach copy","建立副本並附加") :
      l("替换草稿","Replace draft","替換草稿"),"primary");
    const originalLabel = original.textContent;
    let confirming = false;
    function update() {
      if (preview) preview.textContent = replace(text,findings,selected);
      protect.hidden = findings.length > 0 && !selected.size;
      confirming = false;
      original.textContent = originalLabel;
    }
    update();
    return new Promise(resolve => {
      const finish = value => { dialog.close(); host.remove(); resolve(value); };
      cancel.onclick = () => finish(null);
      dialog.oncancel = event => { event.preventDefault(); finish(null); };
      original.onclick = event => {
        if (!event.isTrusted) return;
        if (confirming) return finish({original: true});
        confirming = true;
        original.textContent = l("确认披露原文","Confirm disclosure","確認揭露原文");
      };
      protect.onclick = event => {
        if (event.isTrusted && !protect.hidden) finish({selected: [...selected], recovery:recovery?.checked === true});
      };
      dialog.showModal();
      cancel.focus();
    });
  }

  async function guarded(action) {
    if (busy) return;
    busy = true;
    notify(checking, true);
    try { await action(); }
    catch (error) {
      notify(l("已拦截。","Blocked. ","已攔截。") + (failure[error.message] || failure.blocked));
    } finally { busy = false; }
  }
  function allowOnce(el, value) {
    approved.set(el, {value, url:location.href, until:Date.now() + 25000});
  }
  const inspectAgain = l("请核对草稿，确认后再次发送。","Check your draft and press Send again.","請核對草稿，確認後再次傳送。");
  async function scanText(el, insertion) {
    const original = read(el), url = location.href;
    let draft = original;
    if (insertion !== undefined) {
      if (el instanceof HTMLTextAreaElement) {
        draft = original.slice(0,el.selectionStart) + insertion + original.slice(el.selectionEnd);
      } else {
        const selection = getSelection();
        if (!selection.rangeCount || !el.contains(selection.anchorNode) || !el.contains(selection.focusNode)) fail();
        // Never flatten rich markup with a guessed offset.
        const range = selection.getRangeAt(0);
        const prefix = range.cloneRange();
        prefix.selectNodeContents(el);
        prefix.setEnd(range.startContainer, range.startOffset);
        const suffix = range.cloneRange();
        suffix.selectNodeContents(el);
        suffix.setStart(range.endContainer, range.endOffset);
        if (prefix.toString() + range.toString() + suffix.toString() !== original) fail();
        draft = prefix.toString() + insertion + suffix.toString();
      }
    }
    const result = await call({action:"text",text:draft});
    snapshotValid(el, original, url);
    const decision = result.findings.length ? await review(result, {text:draft}) : {selected:[]};
    if (!decision) return;
    snapshotValid(el, original, url);
    const output = decision.original ? draft : replace(draft, result.findings, decision.selected);
    if (output !== original) {
      write(el, output);
      await new Promise(resolve => setTimeout(resolve, 100));
      snapshotValid(el, output, url);
    }
    allowOnce(el, output);
    if (insertion !== undefined && !result.findings.length) dismiss();
    else notify(inspectAgain);
  }
  function sendAttempt(event, el) {
    if (!el) return;
    const text = read(el);
    if (!busy && !text.trim()) return;
    const approval = approved.get(el);
    if (!busy && approval?.value === text && approval.url === location.href && approval.until > Date.now()) {
      // Permit one gesture's pointerdown/click/submit sequence, only with the exact reviewed text.
      if (event.type === "pointerdown") approval.until = Date.now() + 1200;
      else setTimeout(() => { if (approved.get(el) === approval) approved.delete(el); }, 0);
      dismiss();
      return;
    }
    stop(event);
    guarded(() => scanText(el));
    return false;
  }
  const mime = {
    pdf:"application/pdf", png:"image/png", txt:"text/plain", csv:"text/csv", tsv:"text/tab-separated-values",
    md:"text/markdown", json:"application/json", log:"text/plain",
    docx:"application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    xlsx:"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
  };
  function encode(file) {
    return new Promise((resolve,reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(String(reader.result).split(",")[1]);
      reader.onerror = reader.onabort = () => reject(new Error("blocked"));
      reader.readAsDataURL(file);
    });
  }
  async function attachments(target, files, type) {
    const url = location.href;
    if (files.length > 8 || files.some(file => file.size > 12 * 1024 * 1024) ||
        files.reduce((sum,file) => sum + file.size,0) > 24 * 1024 * 1024) fail("size");
    const transfer = new DataTransfer();
    for (const file of files) {
      const ext = file.name.split(".").pop().toLowerCase();
      const data = await encode(file);
      const scan = await call({action:"scan", data, ext});
      const decision = await review(scan, {file});
      if (!decision) return;
      notify(checking,true);
      if (decision.original) transfer.items.add(file);
      else {
        const options = decision.recovery ? {recovery:true,filename:file.name} : {};
        const result = await call({action:"protect", ext, data, digest:scan.digest, selected:decision.selected, ...options});
        if (!Object.hasOwn(mime, result.ext)) fail();
        const bytes = Uint8Array.from(atob(result.data), c => c.charCodeAt(0));
        if (!bytes.length) fail();
        transfer.items.add(new File([bytes], "IDIA-" + crypto.getRandomValues(new Uint32Array(1))[0].toString(16).padStart(8,"0") + "." + result.ext,
          {type:mime[result.ext]}));
      }
    }
    if (url !== location.href || !target.isConnected || transfer.files.length !== files.length) fail("changed");
    if (type === "input") {
      target.files = transfer.files;
      if (target.files.length !== files.length) fail();
      for (const name of ["input", "change"]) sendEvent(target, new Event(name, {bubbles:true,composed:true}));
    } else {
      const event = type === "drop" ?
        new DragEvent("drop", {bubbles:true,cancelable:true,dataTransfer:transfer}) :
        new ClipboardEvent("paste", {bubbles:true,cancelable:true,clipboardData:transfer});
      if ((event.dataTransfer || event.clipboardData)?.files.length !== files.length) fail();
      sendEvent(target,event);
    }
    notify(l("请核对网站收到的附件。","Check the site's attachment list.","請核對網站收到的附件。"));
  }
  function watch(event, fn) {
    window.addEventListener(event, e => {
      if (!trustedEvents.has(e)) fn(e);
    }, true);
  }
  function advise(el) {
    clearTimeout(typing);
    typing = setTimeout(async () => {
      if (busy || el !== document.activeElement || !el.isConnected) return;
      try {
        const preference = await idiaAPI.runtime.sendMessage({action:"advice"});
        if (!preference?.enabled || busy || el !== document.activeElement) return;
        const value = read(el);
        if (!value.trim() || value.length > 40000) return;
        const result = await call({action:"text", text:value});
        if (!busy && document.activeElement === el && value === read(el) && result.findings.length) {
          notify(l("发现敏感内容，发送前请核对。","Sensitive content found. Review before sharing.","發現敏感內容，傳送前請核對。"));
        }
      } catch { /* Sending always requires a separate, successful review. */ }
    }, 700);
  }
  let heldEnter = false;
  const heldButtons = new WeakMap();
  watch("keydown", event => {
    if (event.key !== "Enter") return;
    if (!event.repeat) heldEnter = false;
    if (event.isComposing || event.keyCode === 229 || event.shiftKey) return;
    const el = editor(event.target);
    if (event.repeat && (heldEnter || el)) { stop(event); return; }
    heldEnter = sendAttempt(event, el) === false;
  });
  // Some editors listen for release events. Hold the entire original gesture,
  // even if a fast native reply has already arrived by the time the key goes up.
  for (const name of ["keypress","keyup"]) watch(name, event => {
    if (event.key === "Enter" && heldEnter) {
      stop(event);
      if (name === "keyup") heldEnter = false;
    }
  });
  watch("submit", event => sendFromControl(event, event.target));
  for (const name of ["pointerdown","mousedown","pointerup","mouseup","click"]) watch(name, event => {
    const input = event.target;
    if (input instanceof HTMLInputElement && input.type === "file") {
      if (name !== "click") return;
      stop(event);
      if (busy) return;
      // The selected path and original bytes stay off the website's file input.
      const chooser = document.createElement("input");
      chooser.type = "file";
      chooser.multiple = input.multiple;
      chooser.accept = input.accept;
      chooser.addEventListener("change", () => {
        const files = [...chooser.files];
        if (files.length) guarded(() => attachments(input, files, "input"));
      }, {once:true});
      chooser.click();
    } else {
      const button = event.target?.closest?.(sendSelector);
      if (!button) return;
      if (name === "pointerdown") heldButtons.delete(button);
      if (heldButtons.get(button) > Date.now()) {
        stop(event);
        if (name === "click") heldButtons.delete(button);
        return;
      }
      if ((name === "pointerdown" || name === "click") && sendFromControl(event, button) === false && name === "pointerdown")
        heldButtons.set(button, Date.now() + 3000);
    }
  });
  // Best effort for showPicker() or other paths that didn't go through a click.
  for (const name of ["input", "change"]) watch(name, event => {
    const input = event.target;
    if (input instanceof HTMLInputElement && input.type === "file") {
      stop(event);
      const files = [...input.files];
      input.value = "";
      if (files.length) guarded(() => attachments(input, files, "input"));
    } else {
      const el = editor(input);
      if (el) {
        approved.delete(el);
        if (!busy && name === "input" && event.isTrusted && !event.isComposing) advise(el);
      }
    }
  });
  for (const name of ["drop", "paste"]) watch(name, event => {
    const data = event.dataTransfer || event.clipboardData;
    const el = editor(event.target);
    if (data?.files.length) {
      stop(event);
      const files = [...data.files];
      guarded(() => attachments(event.target, files, name));
    } else if (el) {
      stop(event);
      const text = data?.getData("text/plain");
      guarded(() => text ? scanText(el, text) : fail());
    }
  });
  // Query only on explicit popup open or refresh. Never return draft contents,
  // tab titles, site addresses or form values to the extension UI.
  idiaAPI.runtime.onMessage?.addListener((message, sender, reply) => {
    if (message?.action !== "guardStatus" || sender?.id !== idiaAPI.runtime.id ||
        sender.url !== idiaAPI.runtime.getURL("popup.html")) return false;
    reply({listening:true, editor:visibleEditors(document).length > 0});
    return false;
  });
})();
