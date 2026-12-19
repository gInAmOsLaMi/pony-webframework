"""Live round-trip for the echo example: server-initiated push ordering.

Start the server first:  /tmp/lv/echo &
Then:                   python3 echo_client.py
Asserts render_full -> render_diff then push (per-cycle ordering).
"""
import json
from wshelpers import ws_connect, Reader, send_text


def main():
    s, buf = ws_connect("127.0.0.1", 8087, "/echo")
    r = Reader(s, buf)

    op, p = r.frame(); m1 = json.loads(p.decode())
    print("open:", m1["t"], m1["d"]); assert m1["t"] == "render_full"
    # slots: text(value), You typed, Length -> ["","","0"]
    assert m1["d"] == ["", "", "0"], m1["d"]

    send_text(s, json.dumps({"t": "event", "e": "typing", "p": {"text": "hi"}}))
    op, p = r.frame(); m2 = json.loads(p.decode()); print("diff:", m2)
    assert m2["t"] == "render_diff" and m2["d"].get("2") == "2", m2

    op, p = r.frame(); m3 = json.loads(p.decode()); print("push:", m3)
    assert m3["t"] == "push" and m3["e"] == "typed" and m3["p"]["length"] == 2, m3

    print("ECHO ROUND-TRIP OK: render_diff then push (ordering verified)")
    s.close()


if __name__ == "__main__":
    main()
