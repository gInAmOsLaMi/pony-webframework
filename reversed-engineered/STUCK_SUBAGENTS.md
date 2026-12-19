# Stuck Subagents — DO NOT RESPAWN WITH SAME APPROACH

These tasks got stuck (looping, repeating the same commands, not progressing).
Do NOT respawn them with the SAME approach. Change the instructions, model, or
task scope if the task needs to be redone.

## How this list works

1. If a subagent gets stuck → **add the TASK here** (not the session ID — every
   spawn gets a new unique ID, so session IDs are useless for tracking).
2. Track: task name, why it got stuck, what to do differently.
3. If the task is later completed successfully → **remove it from this list** to
   keep the list clean.
4. Check this list BEFORE spawning any subagent to avoid repeating a stuck approach.

## Stuck tasks

| Task | Why it got stuck | What to do differently | Status |
|---|---|---|---|
| c-to-pony-bridge deep-dive | Looped on grep/sed of gc.h/trace.h header declarations, never progressed to implementation files | Focus on implementation files (connect.c, codegen.c, genfun.c), not headers. Don't read every line of every header. | RESOLVED — redone successfully with different instructions |
| templates reverse-engineering | Looped on grep for 'HtmlEscape: css escapes unsafe chars' and 'fun ref push', never progressed to writing code | Focus on reading the actual source files (_escaper.pony, _context.pony, parser.pony), not searching for specific test strings. Don't repeat the same grep commands. | RESOLVED — redone successfully (orchestrator finished build; real keyword-boundary bug found, posted as templates#116) |
| multipart_mime implementation (Laguna) | Stalled TWICE at file creation: research completed both times, but only ever produced one malformed 28-line file; second run explicitly reported "repeated issues with file creation" and asked to hand off | CHANGE OF APPROACH: (1) respawn on Nemotron Ultra — Laguna XS is too small for multi-file implementation work; (2) reduced file plan: FOUR files max (types+errors, state machine, parser+formdata, demo), not nine; (3) write-compile-iterate per file. LESSON FOR MAPPING: Laguna = small focused tasks only; heavy multi-file implementation = Ultra | ACTIVE — respawning on Ultra |

## Resolved tasks (removed from active list)

None yet.