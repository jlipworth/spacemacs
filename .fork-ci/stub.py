#!/usr/bin/env python3
"""Stands in for the external programs of the session `full', under their names.

A formatter adds a comment; a checker or a language server reports one problem
in each file. Both name the program, so a session sees that Emacs has called
the right one.
"""
import json
import os
import pathlib
import sys

NAME = os.path.basename(sys.argv[0])
COMMENTS = {"ruff": "#", "prettier": "//", "rustfmt": "//"}


def format_text(text):
    # The arguments of ruff say what it does: sort the imports or format.
    args = [a for a in sys.argv[1:] if a in ("check", "--select", "I", "--fix", "format")] if NAME == "ruff" else []
    line = " ".join([COMMENTS[NAME], NAME, *args]) + "\n"
    return text if line in text else text + line


def formatter():
    files = [pathlib.Path(a) for a in sys.argv[1:] if NAME == "rustfmt" and os.path.isfile(a)]
    for file in files:
        file.write_text(format_text(file.read_text()))
    if not files:
        sys.stdout.write(format_text(sys.stdin.read()))


def zsh():
    print(f"{sys.argv[-1]}:1: from {NAME}", file=sys.stderr)


def cargo():
    print(json.dumps({"root": os.path.abspath("Cargo.toml")}))


def merlin():
    problem = f'((start (line . 1) (col . 0)) (end (line . 1) (col . 1)) (type . "typer") (message . "Error: from {NAME}"))'
    print(f'((class . "return") (value . ({problem if "errors" in sys.argv else ""})) (notifications))')


def send(**message):
    body = json.dumps({"jsonrpc": "2.0", **message}).encode()
    sys.stdout.buffer.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
    sys.stdout.buffer.flush()


def server():
    while True:
        size = 0
        while line := sys.stdin.buffer.readline().strip():
            if line.lower().startswith(b"content-length:"):
                size = int(line.split(b":")[1])
        if not size:
            return
        message = json.loads(sys.stdin.buffer.read(size))
        method = message.get("method")
        if method == "initialize":
            send(id=message["id"], result={"capabilities": {"textDocumentSync": {"openClose": True, "change": 1}}})
        elif method == "textDocument/didOpen":
            start = {"line": 0, "character": 0}
            send(method="textDocument/publishDiagnostics", params={
                "uri": message["params"]["textDocument"]["uri"],
                "diagnostics": [{"range": {"start": start, "end": {**start, "character": 1}}, "message": f"from {NAME}"}]})
        elif method and "id" in message:
            send(id=message["id"], result=None)


if __name__ == "__main__":
    {"zsh": zsh, "cargo": cargo, "ocamlmerlin": merlin, **dict.fromkeys(COMMENTS, formatter)}.get(NAME, server)()
