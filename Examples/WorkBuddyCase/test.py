#!/usr/bin/env python3
"""离线回归。只在临时目录使用这一份公开的模拟案例副本和独立审计文件。"""
import hashlib
import json
import os
import re
import select
import shutil
import subprocess
import sys
import tempfile
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

MCP = "/Applications/IDIA by IORA.app/Contents/MacOS/idia-mcp"
READ, EDIT = "idia_case_read", "idia_case_edit"
APP = Path(sys.argv[1]).resolve()
FIXTURES = Path(sys.argv[2]).resolve()
SAMPLE = FIXTURES / "模拟民事起诉状及附件.docx"
PREFIX = {"w":"http://schemas.openxmlformats.org/wordprocessingml/2006/main"}
REVIEW = "一、支付核验\n请核对 E-07 与 P-02 的同笔记录，避免重复计入。原主张为 8,640.00 元。\n二、下载记录\n记录仅显示请求情况，不能等同于下载人数。"


def test(folder):
    src, policy, template = folder / "案卷.docx", folder / "policy.json", folder / "脱敏模板.docx"
    out, audit = folder / "复核稿", folder / "审计.jsonl"
    out.mkdir()
    shutil.copyfile(SAMPLE, src)
    shutil.copyfile(FIXTURES / "policy.json", policy)
    sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    assert sha(src) == "b3a384aebeeb828439b81d81261033dba846c2cd4eba4d59d4fa7a805cdf3315"
    terms = json.loads(policy.read_text())["terms"]
    prepare = [APP, "--prepare", src, policy, template]
    invalid = folder / "其他内容.docx"
    invalid.write_bytes(src.read_bytes() + b"altered")
    link = folder / "链接.docx"
    link.symlink_to(src)
    for bad in [invalid, link]:
        assert subprocess.run([APP, "--prepare", bad, policy, template], timeout=10, capture_output=True).returncode
        assert not template.exists()
    hard = folder / "硬链接.docx"
    os.link(src, hard)
    assert subprocess.run(prepare, timeout=10, capture_output=True).returncode and not template.exists()
    hard.unlink()
    subprocess.run(prepare, check=True, timeout=15, capture_output=True)
    before = sha(src), sha(template)
    assert subprocess.run(prepare, timeout=10, capture_output=True).returncode
    args = [APP, src, template, out]
    direct = subprocess.run(args, input=b"", timeout=10, capture_output=True)
    assert direct.returncode and not direct.stdout
    print("通过 · 拒绝其他案卷、符号链接、硬链接、原地覆盖和直接启动")
    cmd = [MCP, "--policy", policy, "--allow", READ+","+EDIT, "--audit", audit, "--", *args]
    p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0)
    seq = 0

    def send(method, params=None, notify=False):
        nonlocal seq
        frame = {"jsonrpc":"2.0", "method":method, "params":params or {}}
        if not notify:
            seq += 1
            frame["id"] = seq
        p.stdin.write(json.dumps(frame, ensure_ascii=False).encode()+b"\n")
        if notify:
            return
        assert select.select([p.stdout], [], [], 12)[0], "网关响应超时"
        reply = p.stdout.readline()
        assert reply, "网关或案卷服务停止"
        decoded = json.loads(reply)
        assert decoded["id"] == seq
        return decoded

    def call(name, kwargs=None, deny=False):
        frame = send("tools/call", {"name":name, "arguments":kwargs or {}})
        if deny:
            assert "error" in frame
            return
        return frame["result"]["content"][0]["text"]

    try:
        version = "2025-11-25"
        send("initialize", {"protocolVersion": version, "clientInfo":{"name":"offline-demo","version":"1"}, "capabilities":{}})
        send("notifications/initialized", notify=True)
        assert {t["name"] for t in send("tools/list")["result"]["tools"]} == {READ, EDIT}
        call(EDIT, {"review": REVIEW}, deny=True)
        call(READ, {"path":"../other.docx"}, deny=True)
        call("unlisted", deny=True)
        body = call(READ)
        tokens = re.findall(r"\[[A-Z]+_[A-F0-9]{12}\]", body)
        assert len(tokens) == 74 and len(set(tokens)) == 52 and body.count("[SECRET_") == 3
        assert all(t.casefold() not in body.casefold() for t in terms)
        assert "8,640.00" in body and "E-07" in body and any("P-02  |" in s and "3,600.00" in s for s in body.splitlines())
        print("通过 · 外层网关真实拦截 74 处，共 52 个不同值，三项密钥均已替换，交易未错行")
        for kwargs in ({"review":"加入外链 https://example.com"}, {"review":"请审核 <w:body/>"}, {"review":REVIEW,"path":"../x"}, {"review":123}):
            call(EDIT, kwargs, deny=True)
        assert not list(out.iterdir())
        for _ in range(2):
            message = call(EDIT, {"review":REVIEW})
            assert "IDIA-042-复核稿-" in message and str(folder) not in message
        docs = list(out.glob("IDIA-042-复核稿*.docx"))
        assert len(docs) == 2 and (sha(src), sha(template)) == before
        with zipfile.ZipFile(template) as base, zipfile.ZipFile(docs[0]) as edited:
            assert base.namelist() == edited.namelist()
            assert all(base.read(n)==edited.read(n) for n in base.namelist() if n!="word/document.xml")
            root = ET.fromstring(edited.read("word/document.xml"))
            text = "\n".join(t.text or "" for t in root.findall(".//w:t", PREFIX))
            assert all(t not in text for t in terms) and text.count("[SECRET_") == 3
            assert root.find(".//w:pageBreakBefore", PREFIX) is not None
            assert REVIEW in text
        print("通过 · 禁止未读先写、额外参数和外链，原件不变，Word 独立新页和不重复文件名")
        with template.open("ab") as f:
            f.write(b"altered")
        call(EDIT, {"review":REVIEW}, deny=True)
        assert len(list(out.iterdir())) == 2
    finally:
        p.stdin.close()
        p.wait(timeout=10)
        assert str(folder).encode() not in p.stderr.read()
    rows = [json.loads(row) for row in audit.read_text().splitlines()]
    assert any(e["tool"] == READ and e["direction"] == "response" and e["decision"] == "sanitize" and e["count"] == 74 for e in rows)
    assert not any(t in audit.read_text() for t in terms+[str(folder), "8,640.00"])
    print("通过 · 模板被改动后拒绝编辑，独立审计日志不含案情和路径")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="IDIA-WorkBuddy-") as tmp:
        test(Path(tmp).resolve())
