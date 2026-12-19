/**
 * Native Messaging contract tests and optional isolated Chromium DOM test.
 * Run node Scripts/test-browser.cjs .build/release/idia-host [--dom].
 */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const crypto = require("node:crypto");
const vm = require("node:vm");
const {execFileSync} = require("node:child_process");
const root = path.resolve(__dirname, "..");
const src = path.join(root, "Browser/WebExtension");
const manifest = require(path.join(src, "manifest.json"));
const host = path.resolve(process.argv[2] || path.join(root, ".build/release/idia-host"));
const extensionID = [...crypto.createHash("sha256").update(Buffer.from(manifest.key, "base64")).digest("hex").slice(0,32)]
  .map(v => String.fromCharCode(97 + parseInt(v,16))).join("");
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "idia-test-"));
const env = {...process.env, HOME:tmp, CFFIXED_USER_HOME:tmp};
function read(name) { return fs.readFileSync(path.join(src,name), "utf8"); }
function frames(request) {
  const body = Buffer.from(JSON.stringify(request));
  const header = Buffer.alloc(4);
  header.writeUInt32LE(body.length);
  const response = execFileSync(host, [], {input:Buffer.concat([header,body]), env, maxBuffer:36 * 1024 * 1024});
  const packets = [];
  let offset = 0;
  while (offset < response.length) {
    let size = response.readUInt32LE(offset);
    assert(size > 0 && size < 1024 * 1024);
    offset += 4;
    packets.push(JSON.parse(response.subarray(offset,offset + size).toString()));
    offset += size;
  }
  assert.equal(offset, response.length);
  return packets;
}

let listener;
const chrome = {
  runtime: {
    id:extensionID,
    getURL:name => "chrome-extension://" + extensionID + "/" + name,
    getManifest:() => manifest,
    onMessage:{addListener:fn => listener = fn},
    connectNative:hostName => {
      assert.equal(hostName, "cc.idia.iora.review");
      let onReply;
      return {
        onMessage:{addListener:fn => onReply = fn},
        onDisconnect:{addListener:()=>{}}, disconnect:()=>{},
        postMessage:rq => { for (const frame of frames(rq)) onReply(frame); }
      };
    }
  },
  storage:{session:{get:async () => ({terms:["Project Birch"],advice:true})}}
};
vm.runInNewContext(read("background.js"),{chrome,URL,setTimeout,clearTimeout,TextDecoder,Uint8Array,atob});
function roundtrip(message) {
  return new Promise((resolve,reject) => {
    const sender = {id:extensionID,frameId:0,url:message.action === "ping" ?
      chrome.runtime.getURL("popup.html") : "https://chatgpt.com/"};
    if (!listener(message,sender,resolve)) reject(new Error("Rejected"));
  });
}
function setup() {
  for (const [name,profile] of Object.entries({chrome:"Google/Chrome",edge:"Microsoft Edge",opera:"com.operasoftware.Opera",firefox:"Mozilla"})) {
    const dir = execFileSync("/bin/zsh", [path.join(root,"Browser/setup.zsh"),name,host],{env}).toString().trim();
    assert(dir.startsWith(tmp));
    const ext = JSON.parse(fs.readFileSync(path.join(dir,"manifest.json")));
    const registration = JSON.parse(fs.readFileSync(path.join(tmp,"Library/Application Support",profile,
      "NativeMessagingHosts/cc.idia.iora.review.json")));
    assert.equal(registration.path,host);
    if (name === "firefox") assert.equal(registration.allowed_extensions[0],ext.browser_specific_settings.gecko.id);
    else assert.equal(registration.allowed_origins[0],chrome.runtime.getURL(""));
    for (const item of [ext.action.default_popup, ...ext.content_scripts[0].js, "background.js"]) assert(fs.existsSync(path.join(dir,item)));
  }
}
async function native() {
  setup();
  assert.equal(listener({action:"text"},{id:extensionID,frameId:0,url:"https://example.org"},()=>{}),false);
  assert.equal((await roundtrip({action:"ping"})).ok,true);
  const text = "🚲 联系 alex@example.com · Project Birch";
  const scan = await roundtrip({action:"text",text});
  assert.deepEqual([...scan.findings].map(row => row.kind),["email","custom"]);
  for (const row of scan.findings) assert.equal(text.slice(row.start,row.start+row.length),row.value);
  const file = {ext:"txt", data:Buffer.from(text).toString("base64")};
  const review = await roundtrip({action:"scan", ...file});
  assert(review.ok && review.findings.length === 2 && review.digest);
  const edited = await roundtrip({action:"protect", ...file, selected:[0], digest:review.digest});
  const output = Buffer.from(edited.data,"base64").toString();
  assert(!output.includes("alex@example.com") && output.includes("Project Birch"));
  assert.equal(edited.recoveryIncluded,false);
  assert(!output.includes("BEGIN IDIA V2"));
  assert.equal(review.recoverySupported,true);
  const recoverable = {action:"protect", ...file, selected:[0,1], digest:review.digest, filename:"test.txt", recovery:true};
  assert.equal((await roundtrip(recoverable)).code,"recoveryKey");
  const keyPath = path.join(tmp,"Library/Application Support/IDIA by IORA/browser-recipient.pub");
  fs.writeFileSync(keyPath,"invalid key",{mode:0o600});
  assert.equal((await roundtrip(recoverable)).code,"recoveryKey");
  const {publicKey,privateKey} = crypto.generateKeyPairSync("x25519");
  const keyDER = publicKey.export({format:"der",type:"spki"});
  const recipient = keyDER.subarray(-32);
  fs.writeFileSync(keyPath,recipient,{mode:0o600});
  const restored = await roundtrip(recoverable);
  assert.equal(restored.recoveryIncluded,true);
  const wrapped = Buffer.from(restored.data,"base64").toString();
  assert(!wrapped.includes("alex@example.com") && !wrapped.includes("Project Birch"));
  const envelope = Buffer.from(wrapped.split("-----BEGIN IDIA V2-----\n")[1].split("\n")[0],"base64");
  const magic = Buffer.from("IDIA-PUBLIC-V2\0");
  assert.deepEqual(envelope.subarray(0,magic.length),magic);
  const header = envelope.subarray(0,magic.length+32);
  const ephemeral = crypto.createPublicKey({key:Buffer.concat([keyDER.subarray(0,-32),header.subarray(magic.length)]),
    format:"der", type:"spki"});
  const secret = crypto.diffieHellman({privateKey,publicKey:ephemeral});
  const aad = Buffer.from("cc.idia.iora.mac.envelope.v2");
  const derived = crypto.hkdfSync("sha256",secret,aad,Buffer.concat([header,recipient]),32);
  const sealed = envelope.subarray(header.length);
  const decipher = crypto.createDecipheriv("aes-256-gcm",derived,sealed.subarray(0,12));
  decipher.setAAD(aad);
  decipher.setAuthTag(sealed.subarray(-16));
  const record = Buffer.concat([decipher.update(sealed.subarray(12,-16)),decipher.final()]);
  assert(record.includes(Buffer.from(text)) && record.includes(Buffer.from("test.txt")));
  assert(record.includes(Buffer.from(wrapped.match(/\[EMAIL_[A-F0-9]+\]/)[0])));
  const csv = {...file, ext:"csv"};
  const csvScan = await roundtrip({action:"scan",...csv});
  assert.equal(csvScan.recoverySupported,false);
  assert.equal((await roundtrip({...recoverable,...csv,digest:csvScan.digest,filename:"test.csv"})).code,"recoveryFormat");
  assert(!(await roundtrip({action:"protect", ...file, selected:[0], digest:"mismatch"})).ok);
  assert(!(await roundtrip({action:"protect", ...file, selected:[11], digest:review.digest})).ok);
  assert(!(await roundtrip({action:"scan", ...file,ext:"exe"})).ok);
  assert(!(await roundtrip({action:"scan", ...file,ext:"docx"})).ok);
  assert.equal((await roundtrip({action:"text", text:"a".repeat(200001)})).code,"size");
  assert(!frames({action:"read",path:"/tmp/synthetic"})[0].ok);
  const large = {ext:"txt", data:Buffer.from("alex@example.com\n" + "text ".repeat(120000)).toString("base64")};
  const meta = await roundtrip({action:"scan",...large});
  const bigCopy = await roundtrip({action:"protect",...large,selected:[0],digest:meta.digest});
  assert(bigCopy.ok && bigCopy.data.length > 655360 && !Buffer.from(bigCopy.data,"base64").toString().includes("alex@example.com"));
  console.log("PASS · 4 isolated setups, sender scope, framed Swift host, session terms, UTF-16, selective redaction, invalid input, changed scan, chunking, encrypted original and token recovery with temporary key");
}

async function dom() {
  const {chromium} = require("playwright");
  const executablePath = process.env.IDIA_CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
  const browser = await chromium.launch({executablePath,headless:true,args:["--disable-background-networking","--no-first-run"]});
  try {
    const captures = process.env.IDIA_BROWSER_SCREENSHOT_DIR;
    if (captures) fs.mkdirSync(captures,{recursive:true});
    const page = await browser.newPage({viewport:{width:1050,height:800}});
    await page.context().setOffline(true);
    page.on("pageerror", error => console.error(error));
    await page.exposeFunction("nativeRoundtrip", roundtrip);
    await page.addInitScript(() => {
      globalThis.browser = {runtime:{sendMessage:value => globalThis.nativeRoundtrip(value)},
        i18n:{getUILanguage:()=>"zh-CN"},storage:{session:{get:async () => ({terms:["Project Birch"]})}}};
    });
    await page.goto(require("node:url").pathToFileURL(path.join(src,"popup.html")).href);
    await page.locator('#status[data-ok="true"]').waitFor({timeout:4000});
    if (captures) await page.locator("body").screenshot({path:path.join(captures,"Browser-Popup.png")});
    await page.goto("about:blank");
    await page.setContent('<form><textarea id="prompt-textarea"></textarea><button type="button" data-testid="send-button">Send</button><input type="file"></form>');
    await page.evaluate(() => {
      // Expose the test dialog to Playwright only in this fixture.
      const attach = Element.prototype.attachShadow;
      Element.prototype.attachShadow = function() { return attach.call(this,{mode:"open"}); };
      globalThis.browser = {runtime:{sendMessage:value => globalThis.outage ?
        Promise.reject(new Error("offline")) : globalThis.nativeRoundtrip(value)}, i18n:{getUILanguage:()=>"en-US"}};
    });
    await page.addScriptTag({content:read("locale.js")});
    await page.addScriptTag({content:read("content.js")});
    await page.evaluate(() => {
      globalThis.delivered = [];
      const editor = document.querySelector("textarea");
      const send = () => delivered.push(editor.value);
      document.querySelector("button").onclick = send;
      editor.onkeydown = e => { if (e.key === "Enter") { e.preventDefault(); send(); } };
      document.querySelector("input").onchange = async e => delivered.push(await e.target.files[0].text());
      for (const type of ["drop","paste"]) editor.addEventListener(type, async e => {
        const data = e.dataTransfer || e.clipboardData;
        if (data.files.length) delivered.push(await data.files[0].text());
        else delivered.push(data.getData("text/plain"));
      });
    });
    const editor = page.locator("textarea");
    const send = page.locator('[data-testid="send-button"]');
    const dialog = page.locator("dialog");
    const deliver = async length => page.waitForFunction(n => delivered.length === n, length, {timeout:4000});
    const results = () => page.evaluate(() => delivered);
    const protect = async () => {
      await dialog.locator("button.primary").click({timeout:5000});
      await page.waitForTimeout(230);
    };
    await editor.fill("Test alex@example.com Project Birch");
    await page.getByText(/Sensitive content found/).waitFor({timeout:3500});
    await editor.press("Enter");
    await dialog.waitFor({timeout:5000});
    assert.deepEqual(await results(),[]);
    if (captures) await dialog.screenshot({path:path.join(captures,"Browser-Review.png")});
    await dialog.locator("input").last().uncheck();
    await protect();
    assert.match(await editor.inputValue(), /^Test \[EMAIL_[0-9A-F]+\] Project Birch$/);
    await send.click();
    await deliver(1);
    await editor.fill("alex@example.com");
    await send.click();
    await dialog.getByText("Keep blocked").click();
    assert.equal((await results()).length,1);
    await editor.press("Enter");
    await dialog.waitFor({timeout:4000});
    await editor.evaluate(element => { element.value = "Changed draft changed@example.com"; });
    await protect();
    assert.equal(await editor.inputValue(),"Changed draft changed@example.com");
    assert.equal((await results()).length,1);
    await editor.fill("");
    const transfer = (type, file) => page.evaluate(({type,file}) => {
      const target = document.querySelector("textarea");
      const data = new DataTransfer();
      if (file) data.items.add(new File(["alex@example.com"], "unsafe.txt",{type:"text/plain"}));
      else data.setData("text/plain","alex@example.com");
      target.dispatchEvent(type === "drop" ? new DragEvent(type,{bubbles:true,cancelable:true,dataTransfer:data}) :
        new ClipboardEvent(type,{bubbles:true,cancelable:true,clipboardData:data}));
    },{type,file});
    await transfer("paste",false);
    await protect();
    assert.match(await editor.inputValue(),/^\[EMAIL_/);
    for (const type of ["drop","paste"]) {
      await transfer(type,true);
      const recovery = dialog.getByLabel("Include encrypted recovery data");
      assert.equal(await recovery.isChecked(),false);
      if (type === "paste") {
        await recovery.check();
        if (captures) await dialog.screenshot({path:path.join(captures,"Browser-Recovery.png")});
      }
      await protect();
    }
    await deliver(3);
    const chooser = page.waitForEvent("filechooser");
    await page.locator("input[type=file]").click();
    await (await chooser).setFiles({name:"sample.txt",mimeType:"text/plain",buffer:Buffer.from("alex@example.com")});
    await protect();
    await deliver(4);
    const received = await results();
    assert(received.every(text => text.includes("[EMAIL_") && !text.includes("alex@example.com")));
    assert.deepEqual(received.map(text => text.includes("BEGIN IDIA V2")),[false,false,true,false]);
    await page.evaluate(() => {
      const field = document.createElement("div");
      field.setAttribute("contenteditable","true");
      field.setAttribute("role","textbox");
      field.textContent = "Rich text alex@example.com";
      document.body.append(field);
      field.focus();
    });
    await page.keyboard.press("Enter");
    await protect();
    assert.match(await page.locator('[role=textbox]').innerText(),/^Rich text \[EMAIL_/);
    await page.evaluate(() => { globalThis.outage = true; });
    await editor.fill("alex@example.com");
    await editor.press("Enter");
    await page.getByText(/Blocked.*Cannot reach/).waitFor({timeout:5000});
    assert.equal((await results()).length,4);
    console.log("PASS · offline Chromium fixture, popup, Swift host, text and rich editors, advisory, Send and Enter, selective edit, block, changed draft, paste, drop, chooser, bridge failure");
  } finally { await browser.close(); }
}
(async () => {
  try {
    await native();
    if (process.argv.includes("--dom")) await dom();
  } finally { fs.rmSync(tmp,{recursive:true,force:true}); }
})().catch(error => { console.error(error); process.exitCode = 1; });
