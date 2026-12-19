"""Live round-trip for the counter example: split-render diff engine.

Start the server first:  /tmp/lv/counter &
Then:                   python3 counter_client.py
Asserts render_full -> render_diff(0->1->2->1) -> heartbeat_ack.
"""
import json
from wshelpers import ws_connect, Reader, send_text


def main():
    s, buf = ws_connect("127.0.0.1", 8081, "/counter")
    r = Reader(s, buf)

    op, p = r.frame(); m1 = json.loads(p.decode())
    print("frame1:", json.dumps(m1)[:160])
    assert m1["t"] == "render_full", "expected render_full, got %s" % m1["t"]
    assert "0" in m1["d"], "expected count 0 in dynamics: %s" % m1["d"]
    assert len(m1["s"]) == len(m1["d"]) + 1, "statics != dynamics+1: %s" % m1

    send_text(s, json.dumps({"t": "event", "e": "increment", "p": None}))
    op, p = r.frame(); m2 = json.loads(p.decode())
    print("frame2:", json.dumps(m2)[:160])
    assert m2["t"] == "render_diff" and m2["d"].get("0") == "1", m2

    send_text(s, json.dumps({"t": "event", "e": "increment", "p": None}))
    op, p = r.frame(); m3 = json.loads(p.decode())
    print("frame3:", json.dumps(m3)[:160])
    assert m3["t"] == "render_diff" and m3["d"].get("0") == "2", m3

    send_text(s, json.dumps({"t": "event", "e": "decrement", "p": None}))
    op, p = r.frame(); m4 = json.loads(p.decode())
    print("frame4:", json.dumps(m4)[:160])
    assert m4["t"] == "render_diff" and m4["d"].get("0") == "1", m4

    send_text(s, json.dumps({"t": "heartbeat"}))
    op, p = r.frame(); m5 = json.loads(p.decode())
    print("frame5:", json.dumps(m5)[:160])
    assert m5["t"] == "heartbeat_ack", m5

    print("WS ROUND-TRIP OK: render_full -> render_diff x3 -> heartbeat_ack")
    s.close()


if __name__ == "__main__":
    main()
