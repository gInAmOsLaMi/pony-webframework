# Framework Studies — Consolidated Report

**Date:** 2026-12-18
**Compiled by:** Eplok (partner, autonomous mode)
**Frameworks studied:** Vue.js, React, Laravel, Next.js, Phoenix LiveView
**Total analysis:** 3,454 lines across 5 frameworks

## Executive Summary

This report consolidates the findings from five major web framework studies: Vue.js, React, Laravel, Next.js, and Phoenix LiveView. The goal is to extract the best design patterns and wisdom from each framework and identify how they can be integrated into the Pony web framework (`pony-webframework`).

## Key Insights Across All Frameworks

### 1. Component-Based Architecture is Universal

**All five frameworks** use components as the fundamental unit of UI composition:

- **Vue.js:** Single-file components (`.vue` files) with template + logic + style
- **React:** Function components with hooks (stateful logic without classes)
- **Laravel:** Blade components (reusable view templates)
- **Next.js:** React components with file-based routing
- **Phoenix LiveView:** Function components with `mount`/`render` lifecycle

**Lesson for Pony:** Components should be the core abstraction. Use Pony's type system to enforce component purity and clear boundaries.

### 2. Reactivity and State Management

**Three approaches** to reactivity emerged:

- **Effect-based (Vue.js):** `track → trigger → re-run` cycle eliminates "forget to unsubscribe" bugs
- **Snapshot-based (React):** Each render gets a frozen view of state; updates create new snapshots
- **Change-tracked (Phoenix LiveView):** Explicit `assign` marks keys dirty; framework trusts the developer

**Lesson for Pony:** Use actors for reactivity. Effects become actors that receive "invalidate" messages. Pony's actor system handles scheduling, batching, and priority naturally.

### 3. Virtual DOM vs Server-Driven Rendering

**Two rendering philosophies** emerged:

- **Client-side (Vue, React, Next.js):** Virtual DOM for efficient updates, rendered in the browser
- **Server-driven (Phoenix LiveView, Laravel Blade):** Server renders HTML, sends diffs to browser

**Lesson for Pony:** Support both approaches. Use Pony's compile-time execution for template analysis (like Vue's compiler-informed VDOM), and actors for server-driven rendering (like Phoenix LiveView).

### 4. File-Based and Convention-Over-Configuration Routing

**Multiple frameworks** use file-based routing:

- **Next.js:** `pages/` or `app/` directory with special file names (`page.tsx`, `layout.tsx`, `loading.tsx`)
- **Laravel:** Convention-based routing (`routes/web.php`, `App\Models` namespace)
- **Phoenix LiveView:** `live` routes in the router with `live_session` for scopes

**Lesson for Pony:** Scan a directory for `.pony` files, derive routes from paths, map special names to special behaviors. Provide sensible defaults with escape hatches.

### 5. Middleware and Pipeline Patterns

**All frameworks** use middleware pipelines:

- **Laravel:** "Onion" model — requests pass through layers from outside to inside
- **Next.js:** Middleware for routing logic, authentication, redirects
- **Phoenix LiveView:** `attach_hook`/`on_mount` middleware pipeline
- **Vue/React:** Middleware-like patterns (Vue plugins, React context providers)

**Lesson for Pony:** Model middleware as function composition: `(Request, Next) => Response` chain. This is directly portable to Pony.

### 6. Caching and Performance Optimization

**Advanced caching strategies** emerged:

- **Next.js:** Cache functions (not routes) with `use cache`, `cacheLife`, and `cacheTag`
- **Vue.js:** Compiler-informed optimizations (patch flags, static hoisting)
- **React:** Memoization (`React.memo`, `useMemo`, `useCallback`)
- **Phoenix LiveView:** Diff-based updates with fingerprinting (unchanged regions cost zero bytes)

**Lesson for Pony:** Expose a cache capability keyed by handler hash + args, with a tag store for invalidation. Use Pony's compile-time execution for template analysis and optimization hints.

### 7. Streaming and Incremental Updates

**Modern rendering strategies** emphasize streaming:

- **Next.js:** Partial Prerendering (PPR) — static shell loads instantly, dynamic content streams in
- **Phoenix LiveView:** Streams for incremental list updates (`LiveStream`)
- **React:** Suspense for declarative loading states
- **Vue.js:** Async components with `<Suspense>`

**Lesson for Pony:** Make streaming responses a primitive — a handler returns a stream of chunks, some ready now, some deferred, resolved concurrently by actors.

## Top 10 Design Patterns for the Pony Web Framework

Based on the consolidated analysis, here are the top 10 design patterns to integrate:

### 1. **Two-Phase Rendering Architecture** (from Vue.js)
Compile-time analysis generates "render plans" with explicit optimization markers. Runtime respects markers but can fall back to full diffing for dynamic cases.

**Pony implementation:** Use Pony's compile-time execution for template analysis, generating render plans with optimization hints.

### 2. **Actor-Based Reactivity** (from Vue.js + Phoenix LiveView)
Effects become actors that receive "invalidate" messages. The actor system handles scheduling, batching, and priority.

**Pony implementation:** Leverage Pony's actor model — effects are actors, state changes send "invalidate" messages, the actor mailbox handles batching naturally.

### 3. **Slots as Lazy Render Functions** (from Vue.js)
Components receive slot functions that are only invoked when needed. Dependency tracking happens in the child's context.

**Pony implementation:** Use Pony's function types and closures — components receive slot functions with deferred evaluation.

### 4. **Component-Level Rendering Boundaries** (from Next.js)
Instead of "this route is static or dynamic," each component decides. Static parts render instantly; dynamic parts stream in behind `<Suspense>`.

**Pony implementation:** Make streaming responses a primitive — handlers return streams of chunks, resolved concurrently by actors.

### 5. **Colocated Data Fetching** (from Next.js)
Fetch data inside the component that renders it (not separate `getServerSideProps`). Use per-request memoization to deduplicate.

**Pony implementation:** Let handlers query the DB and render in one function, with a per-request memoization scope and natural actor concurrency for parallel queries.

### 6. **Cache Functions, Not Routes** (from Next.js)
`use cache` on a function with `cacheLife` and optional `cacheTag`. Cache keys derive from the implementation hash + arguments.

**Pony implementation:** Expose a cache capability keyed by handler hash + args, with a tag store and `Maybe`/`None` for misses.

### 7. **Middleware Pipeline** (from Laravel + Next.js + Phoenix LiveView)
Model middleware as function composition: `(Request, Next) => Response` chain. Requests pass through layers from outside to inside; responses pass back through.

**Pony implementation:** Directly portable — use Pony's function types and closures for the middleware chain.

### 8. **Two-Phase Initialization** (from Laravel)
Separate "binding" from "using." During `register()`, bind things to the container. During `boot()`, you can use anything.

**Pony implementation:** Actor initialization pattern — first create all actor references, then start them.

### 9. **Hook/Middleware Pipeline for Cross-Cutting Concerns** (from Phoenix LiveView)
`{:cont}/{:halt}` reductions cleanly separate "every event" behavior from view-specific behavior.

**Pony implementation:** Maps to Pony's `recover`/`consume` — use Pony's capability system for explicit control flow.

### 10. **Test the Server, Not the Browser** (from Phoenix LiveView)
The client JS is "generic morphdom," assumed correct; test fidelity comes from running real server processes.

**Pony implementation:** Use Pony's test framework to test server-side rendering and state management, with mocked browser events.

## Gaps in the Current Pony Web Framework

Based on the framework studies, here are the gaps in `pony-webframework` that should be addressed:

### 1. **Diff Engine with Fingerprinting** (from Phoenix LiveView)
**Priority:** HIGH — highest value for bandwidth optimization

The current `livery` implementation re-renders entire components on state changes. Phoenix LiveView's diff engine with fingerprinting makes unchanged regions cost zero bytes.

**Recommendation:** Implement a diff engine that fingerprints template regions and splits them into static and dynamic parts. Send only the changed parts over the wire.

### 2. **Streaming Responses** (from Next.js)
**Priority:** HIGH — enables partial prerendering and better UX

The current framework doesn't support streaming responses. Next.js's Partial Prerendering (PPR) lets static shells load instantly while dynamic content streams in.

**Recommendation:** Make streaming responses a primitive — handlers return streams of chunks, resolved concurrently by actors.

### 3. **Per-Request Memoization Scope** (from Next.js)
**Priority:** MEDIUM — reduces redundant database queries

Next.js's `React.cache` deduplicates queries within a request. The current framework doesn't have this.

**Recommendation:** Add a per-request memoization scope where query results are cached and shared between components rendered in the same request.

### 4. **Hook/Middleware Pipeline** (from Phoenix LiveView)
**Priority:** MEDIUM — cleaner separation of cross-cutting concerns

Phoenix LiveView's `attach_hook`/`on_mount` middleware pipeline cleanly separates "every event" behavior from view-specific behavior.

**Recommendation:** Implement a hook pipeline using Pony's `recover`/`consume` for explicit control flow.

### 5. **Async Tasks with Loading States** (from Phoenix LiveView)
**Priority:** MEDIUM — better UX for long-running operations

Phoenix LiveView's `assign_async` with `AsyncResult` loading states provides better UX for async operations.

**Recommendation:** Implement `assign_async` using `Actor.spawn` + monitors + `AsyncResult` loading states.

### 6. **Streams for Incremental List Updates** (from Phoenix LiveView)
**Priority:** LOW — nice-to-have for large lists

Phoenix LiveView's `LiveStream` solves the "large list update" problem elegantly.

**Recommendation:** Implement streams for incremental list updates, so only changed items are sent over the wire.

## Conclusion

The five framework studies reveal consistent wisdom across different ecosystems:

1. **Component-based architecture** is universal
2. **Reactivity and state management** can be modeled with actors
3. **Virtual DOM vs server-driven rendering** — support both approaches
4. **File-based routing and conventions** reduce boilerplate
5. **Middleware pipelines** are a universal pattern
6. **Caching and performance optimization** require careful design
7. **Streaming and incremental updates** improve UX

The Pony web framework (`pony-webframework`) already has the right building blocks — actors for concurrency, a router, templates, and a database layer. The framework studies suggest concrete additions:

- **A diff engine with fingerprinting** (highest value)
- **Streaming responses as a primitive**
- **Per-request memoization scope**
- **Cache capability with tags**
- **Hook/middleware pipeline**
- **Async tasks with loading states**
- **Streams for incremental updates**

By integrating these patterns, the Pony web framework can rival Vue.js, React, Laravel, Next.js, and Phoenix LiveView — while leveraging Pony's unique strengths: **actor-based concurrency, compile-time execution, and type safety**.

## References

- **Vue.js study:** `/home/pony/aslacradio/pony-webframework/reversed-engineered/framework-studies/vue/README.md` (437 lines)
- **React study:** `/home/pony/aslacradio/pony-webframework/reversed-engineered/framework-studies/react/README.md` (664 lines)
- **Laravel study:** `/home/pony/aslacradio/pony-webframework/reversed-engineered/framework-studies/laravel/README.md` (1072 lines)
- **Next.js study:** `/home/pony/aslacradio/pony-webframework/reversed-engineered/framework-studies/nextjs/README.md` (777 lines)
- **Phoenix LiveView study:** `/home/pony/aslacradio/pony-webframework/reversed-engineered/framework-studies/phoenix-liveview/README.md` (504 lines)

**Total analysis:** 3,454 lines across 5 frameworks