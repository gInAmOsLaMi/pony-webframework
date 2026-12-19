"""Live round-trip for the todo example: component registry + event routing.

Start the server first:  /tmp/lv/todo &
Then:                   python3 todo_client.py
Asserts render_full -> add (register/update component) -> toggle (lv-target)
-> bad target (error/unknown_component) -> delete (unregister).
"""
import json
from wshelpers import ws_connect, Reader, send_text


def main():
    s, buf = ws_connect("127.0.0.1", 8086, "/todo")
    r = Reader(s, buf)

    op, p = r.frame(); m1 = json.loads(p.decode())
    print("open:", m1["t"], "dynamics=", m1.get("d"))
    assert m1["t"] == "render_full"
    # template order: {{ items }} then {{ count }} -> slot0 items, slot1 count
    assert m1["d"][0] == "" and m1["d"][1] == "0", m1["d"]

    # add a todo -> parent registers + updates a component
    send_text(s, json.dumps({"t": "event", "e": "add", "p": {"text": "buy milk"}}))
    op, p = r.frame(); m2 = json.loads(p.decode())
    print("add diff:", json.dumps(m2)[:200])
    assert m2["t"] == "render_diff"
    assert "buy milk" in m2["d"].get("0", ""), m2
    assert m2["d"].get("1") == "1", m2
    assert 'lv-target="todo-1"' in m2["d"]["0"], "component did not render its target id"

    # toggle the component (lv-target routes to the component, not the parent)
    send_text(s, json.dumps({"t": "event", "e": "toggle", "p": None, "c": "todo-1"}))
    op, p = r.frame(); m3 = json.loads(p.decode())
    print("toggle diff:", json.dumps(m3)[:200])
    assert m3["t"] == "render_diff"
    assert "Undo" in m3["d"].get("0", ""), m3

    # unknown component target -> error frame, no render
    send_text(s, json.dumps({"t": "event", "e": "toggle", "p": None, "c": "nope"}))
    op, p = r.frame(); m4 = json.loads(p.decode())
    print("bad target:", json.dumps(m4))
    assert m4["t"] == "error" and m4["reason"] == "unknown_component", m4

    # delete via parent (lv-value-id) -> component unregistered, items empties
    send_text(s, json.dumps({"t": "event", "e": "delete", "p": {"id": "todo-1"}}))
    op, p = r.frame(); m5 = json.loads(p.decode())
    print("delete diff:", json.dumps(m5)[:200])
    assert m5["t"] == "render_diff"
    assert m5["d"].get("0") == "" and m5["d"].get("1") == "0", m5

    print("TODO ROUND-TRIP OK: components register/update/render/toggle/unregister + event routing")
    s.close()


if __name__ == "__main__":
    main()
