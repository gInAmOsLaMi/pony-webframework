"""
Lori: a clean TCP/SSL networking layer (reverse-engineered).

Re-implementation of the ponylang lori/net package, studied for
bug-prevention patterns: seven-state connection machine, Happy Eyeballs
straggler cleanup, one terminal callback per send token, graceful versus
hard close paths, handshake completing before application notification,
close_notify after the write queue drains, backpressure re-arming,
per-connection timers, and application-controlled read yielding.

Layers: `TCPBackend` traits for platform socket operations, `TCPConnection`
and `TCPListener` state machines, and actor traits that applications
implement to receive lifecycle events.
"""
