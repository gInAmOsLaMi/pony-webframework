# Next.js Framework Study

What Next.js is, how it works, and what a Pony web framework can learn from it.
Studied from the Next.js 16.5 docs (nextjs.org/docs) and the `packages/next`
source tree on the `canary` branch of github.com/vercel/next.js.

This is a design-pattern study, not a tutorial. Every section ends with what
matters for a Pony web framework.

---

## 1. What Next.js is

Next.js is a React framework that adds conventions, a compiler, and a server
runtime on top of React. Its stated job: "You use React Components to build user
interfaces, and Next.js for additional features and optimizations" plus
"automatically configures lower-level tools like bundlers and compilers."
(docs/ root page)

The core package is `packages/next`. Its `src/` tree splits into:

- `src/build` — the build pipeline (webpack or Turbopack)
- `src/server` — the Node.js server: routing, rendering, caching
- `src/client` — the browser runtime: hydration, router, prefetching
- `src/shared/lib` — code shared between server and client
- `src/export` — static HTML export
- `src/lib` — config, constants, general utilities

The `src/server` directory is the heart. It contains `next-server.ts`,
`render.tsx`, the `app-render/` and `route-modules/` subsystems, the
`use-cache/` machinery, and `route-kind.ts` / `route-definitions/` /
`route-matches/` — the router. The file layout tells you the architecture:
routing, rendering, and caching are separate subsystems glued together by the
server.

---

## 2. Rendering strategies

### The spectrum, not a switch

Most frameworks draw a hard line: a page is static or dynamic, decided at
build time per route. Next.js rejects this. Its own words
(docs/app/guides/rendering-philosophy):

> "Most web frameworks draw a hard line between static and dynamic at the route
> level... Next.js takes a different approach: the boundary between static and
> dynamic is at the component level, not the route level."

This is the single most important design idea in Next.js. A single page can
have:

- a **static shell** (the parts known at build time) that renders instantly,
- **cached content** (marked `use cache`) that revalidates on its own schedule,
- **dynamic content** that streams in at request time behind `<Suspense>`.

All three coexist in one HTTP response. The name for this is **Partial
Prerendering (PPR)**, the default when Cache Components is enabled.

### The rendering modes

1. **Prerendering (SSG / ISR)** — happens at build time or during revalidation.
   Output is cached as HTML + an RSC payload. Static routes become plain files
   on disk or in a CDN.

2. **Dynamic rendering (SSR)** — happens per request. The route is rendered on
   the server for each request, streaming HTML and the RSC payload as data
   resolves.

3. **Client-side rendering (CSR)** — Client Components (`"use client"`) run in
   the browser. They handle state, event handlers, browser APIs.

### How the pieces fit together on the wire

On the server (docs/app/getting-started/server-and-client-components):

- Server Components render into the **RSC Payload** — a serialized
  representation of the rendered Server Component tree. It contains rendered
  output, placeholders for Client Components, and the props passed from Server
  to Client Components.
- Client Components + the RSC Payload are used to **prerender HTML**.

On the client, first load:

1. HTML shows a fast non-interactive preview.
2. RSC Payload reconciles the Client and Server trees.
3. JavaScript **hydrates** Client Components — attaching event handlers to make
   the static HTML interactive.

On subsequent navigations:

- The RSC Payload is prefetched and cached for instant client-side navigation.
- Client Components render entirely on the client.

### When to use each

- **Prerender** when content is known at build time (marketing pages, docs).
- **Dynamic render** when content depends on the request (user dashboards,
  search results).
- **Stream** (`loading.tsx` or `<Suspense>`) when parts of a page are slow. The
  user sees the shell and loading states immediately; slow parts swap in.
- **Cache** (`use cache`) for expensive data that changes rarely — a DB query,
  an API call. Cache a *function*, not a route.

### What Pony can learn

- **Component-level rendering boundaries beat route-level.** Instead of "this
  route is static," a Pony framework could let a handler return a *streaming
  response*: some parts resolved now (and cacheable), some parts marked as
  deferred and filled in later. Pony actors and `next`-style generators map
  naturally onto this.
- **Streaming as the default escape hatch.** Next.js makes streaming the way to
  handle slow data. A Pony framework should treat "respond with a stream of
  chunks" as a first-class response type, not an afterthought.
- **The RSC payload idea.** The separation between "the rendered tree as data"
  (RSC payload) and "the rendered tree as HTML" is powerful. HTML is for the
  first paint; the payload is for client-side navigation and reconciliation. A
  Pony framework that serves an SPA could adopt the same split: render server
  components to a serializable tree, ship it, hydrate on the client.

---

## 3. File-based routing

### The conventions

Routes are defined by the folder structure under `app/`. A folder is a URL
segment; special files inside give the segment behavior:

| File | Role |
|---|---|
| `page.tsx` | the leaf UI for a route; makes a segment publicly accessible |
| `layout.tsx` | shared UI wrapping a segment and its children; receives `children` |
| `loading.tsx` | a `<Suspense>` boundary + fallback UI for the segment |
| `error.tsx` | an error boundary for the segment (must be a Client Component) |
| `not-found.tsx` | 404 UI for the segment |
| `route.ts` | an API route handler (GET/POST/PUT/DELETE/PATCH/HEAD/OPTIONS) |
| `template.tsx` | a layout that re-renders on navigation (unlike `layout`) |
| `default.tsx` | a fallback for parallel routes with no `page` |
| `proxy.ts` | request interception (renamed from `middleware.ts` in v16) |
| `instrumentation.ts` | server-startup code |

The **root layout** (`app/layout.tsx`) is required and must contain `<html>` and
`<body>`. Layouts nest by folder nesting. On navigation, layouts preserve state,
remain interactive, and do not rerender — only the `page` changes.
(docs/app/getting-started/layouts-and-pages)

### Dynamic routes

Wrap a segment in square brackets: `app/blog/[slug]/page.tsx` matches
`/blog/a`, `/blog/b`, etc. The captured value arrives as the `params` prop —
which in v15+ is a **Promise**, not a plain object. You `await` it (server) or
use React's `use()` (client).

- `[slug]` → `{ slug: string }`
- `[...slug]` → `{ slug: string[] }` (catch-all: matches any number of trailing
  segments)
- `[[...slug]]` → `{ slug?: string[] }` (optional catch-all: also matches the
  bare `/shop`)

### Route groups

Folders wrapped in parentheses — `app/(marketing)/blog/page.tsx` — group routes
without adding a URL segment. They are for organizing code and applying different
layouts to different sections. The parens are stripped from the route literal
used by the type helpers.

### Intercepting routes

`app/@modal/(.)gallery/[id]/page.tsx` loads a route inside the current layout
while masking the browser URL — the pattern behind modals. The `(.)` segment
means "intercept at this level." Paired with a `default.tsx`, the same layout
slot renders one thing on a direct visit and another on a client transition.

### Parallel routes

`@slot` folders let you render multiple pages in the same view, navigated
independently. Used for dashboards with independent regions.

### Middleware / Proxy

`proxy.ts` (renamed from `middleware.ts` in Next.js 16) runs before a request
completes: rewrite, redirect, set headers, or respond directly. It exports a
single `proxy(request, event)` function plus an optional `config.matcher` to
target paths.

Key design decisions worth noting:

- **It runs before rendering**, in a separate runtime. It must not rely on
  shared modules or globals with the app — it can be deployed to a CDN edge.
- **The rename from "middleware" to "proxy" is deliberate.** The docs state the
  reason plainly: "the term 'middleware' can often be confused with Express.js
  middleware... Next.js is moving forward to provide better APIs... so
  developers can achieve their goals without Middleware." They are actively
  trying to make this feature *less* used.
- **Execution order is explicit**: config headers → config redirects → proxy →
  config beforeFiles rewrites → filesystem routes → config afterFiles → dynamic
  routes → config fallback rewrites.
- **Server Functions are not separate routes in this chain** — they are POSTs to
  the route where they are used, so a proxy matcher that excludes a path also
  skips Server Function calls on that path. The docs warn: "Always verify
  authentication and authorization inside each Server Function rather than
  relying on Proxy alone."

### Route segment config

Each segment can export config: `dynamic`, `revalidate`, `fetchCache`,
`runtime`, `maxDuration`, `dynamicParams`, `preferredRegion`. These are
per-segment, so one route can be static and another dynamic within the same
tree. (Note: Cache Components does not support the `dynamic`, `dynamicParams`,
`revalidate`, `fetchCache`, or `runtime` exports.)

### What Pony can learn

- **Convention over configuration, but with escape hatches.** File-based routing
  means zero routing boilerplate. A Pony framework could scan a directory for
  `.pony` files and derive routes from paths, with special names (`page`,
  `layout`, `route`) mapping to special behaviors.
- **The layout/page separation is the real win.** It is not just routing — it is
  a composition model where shared UI is preserved across navigations and only
  the leaf changes. A Pony framework with a `render_layout` + `render_page`
  split would get this for free.
- **Params as promises.** Next.js made `params` a Promise specifically so that
  param access is deferred — a component can start rendering its static parts
  while awaiting the dynamic param value. This is the component-level rendering
  boundary in miniature. A Pony framework could model route params as a
  capability that a handler can choose to await (dynamic) or ignore (static).
- **Middleware should be a last resort.** Next.js renamed it to "proxy" and
  documented why. A Pony framework should put interceptors/middleware at the
  edge (the server actor) and keep them thin, pushing logic into handlers where
  it is testable.

---

## 4. API routes

### Route Handlers (`route.ts`)

A `route.ts` file exports functions named after HTTP methods:

```ts
export async function GET(request: NextRequest) {}
export async function POST(request: Request) {}
export async function PUT() {}
export async function DELETE() {}
export async function PATCH() {}
export async function HEAD() {}
export async function OPTIONS() {}
```

If `OPTIONS` is not defined, Next.js auto-implements it and sets the `Allow`
header. The request is a Web `Request` (or `NextRequest`, an extension with
`cookies` and a parsed `nextUrl`). The response is a Web `Response`. No
`bodyParser` config needed — unlike the old Pages Router API routes.

Route Handlers share the same route segment config as pages, and support
dynamic segments (`app/items/[slug]/route.ts`), streaming (return a
`ReadableStream`), and static generation via `generateStaticParams`.

### The runtime split: Node.js vs Edge

Each route declares its runtime via `export const runtime = 'nodejs' | 'edge'`.

- **Node.js runtime**: full Node.js APIs, longer execution, larger bundles.
- **Edge runtime**: runs at the CDN edge, limited to Web APIs, faster cold
  starts, shorter time limits.

In Next.js 16, Proxy defaults to the Node.js runtime, and the `runtime` config
is not available in Proxy files (setting it throws). The docs are steering users
toward Node.js for everything except deliberately edge-deployed code.

### Errors and redirects in handlers

- `redirect('/url')` throws a framework-handled control-flow exception. Code
  after it does not execute.
- `notFound()` throws and renders the nearest `not-found.tsx`.
- For expected errors (validation failures), return a value, do not throw:
  `return Response.json({ error: '...' }, { status: 400 })`.

### What Pony can learn

- **Method-named exports are a clean convention.** A Pony router could map
  `fn get(req)`, `fn post(req)` on a type to HTTP methods, avoiding a DSL.
- **The Web Request/Response types are portable.** Next.js standardized on
  standard Web APIs for route handlers so code is runtime-agnostic. A Pony
  framework should define its own `Request`/`Response` vocabulary that is
  backend-independent, so handlers do not know or care whether they run on a
  local server or an edge worker.
- **Auto-OPTIONS is a nice touch.** Deriving the `Allow` header from defined
  methods removes boilerplate and prevents CORS misconfiguration.

---

## 5. Data fetching

### Server Components fetch directly

The headline change from the Pages Router: **there is no `getServerSideProps`
or `getStaticProps` in the App Router.** You fetch data inside the component:

```tsx
export default async function Page() {
  const data = await fetch('https://api.vercel.app/blog')
  const posts = await data.json()
  return <ul>{posts.map(...)}</ul>
}
```

This works because the component *is* the server. Credentials and query logic
never reach the client bundle. Data fetching is colocated with the UI that
needs it — no prop drilling through a props function.

Key behaviors:

- **Identical `fetch` calls in a component tree are memoized** by default. Fetch
  in the component that needs the data instead of drilling props.
- **`fetch` is not cached by default** and blocks rendering until complete. Use
  `use cache` to cache results, or `<Suspense>` to stream fresh data.
- **`React.cache`** deduplicates non-fetch data access (ORM/DB queries) within
  one request. Scoped to the current request only.

### Streaming and parallel fetching

- Sequential awaits inside a component block each other. Call `fetch` then
  `await Promise.all([...])` to run requests in parallel.
- Layouts and pages render in parallel by default — each segment starts fetching
  as soon as possible.
- **Preloading**: call a data-fetching function without `await` before blocking
  work, then `await` it in the consuming component. The fetch deduplicates, so
  the request started during preload is reused. This avoids request waterfalls.

### Server Functions / Server Actions (`use server`)

A **Server Function** is an async function that runs on the server, callable
from the client over the network. Marked with `'use server'`. Used as a
**Server Action** when passed to a `<form action={...}>` or
`<button formAction={...}>`.

```ts
'use server'
export async function createPost(formData: FormData) {
  const session = await auth()
  if (!session?.user) throw new Error('Unauthorized')
  // mutate, revalidate
  revalidatePath('/posts')
}
```

Security model, stated plainly in the docs: "Server Functions are reachable via
direct POST requests, not just through your application's UI. Always verify
authentication and authorization inside every Server Function."

After a mutation, you can:

- `refresh()` — refresh the client router so UI shows latest state.
- `revalidatePath('/posts')` / `revalidateTag('posts')` — invalidate cached data.
- `redirect('/posts')` — redirect after mutation.
- Set/delete cookies — Next.js re-renders the current page so UI reflects the
  new cookie.

### Client-side fetching

For interactivity, use a library (SWR, TanStack Query) in a Client Component.
Pass initial data from a Server Component as a prop to avoid a second round trip
and coordinate the caches.

### What Pony can learn

- **Colocate data fetching with the view.** This is the biggest ergonomics win
  of the App Router. A Pony framework should let a handler query the database
  and render in one function, not split across a "fetch" phase and a "render"
  phase.
- **`Promise.all` for parallel I/O maps to Pony actors.** A Pony handler can
  spawn concurrent queries as actors and `await` all of them. The waterfall
  problem Next.js solves with `Promise.all` is structural in Pony — you can
  naturally send messages to multiple actors and collect results.
- **Memoization within a request.** Next.js deduplicates identical fetches per
  request. A Pony framework could give each request a scope (an actor mailbox or
  a `Map` keyed by request ID) where query results are cached and shared between
  components rendered in the same request.
- **Server Actions are "RPC with auth built in."** The pattern — a server-side
  function invoked from the client, always re-checked for auth — is worth
  copying. In Pony, a server action could be a message to a handler actor that
  always receives the session, never trusting the client.

---

## 6. Caching and revalidation

This is where Next.js 16 is most ambitious and most complex.

### `use cache`

A directive that marks an async function or component as cacheable:

```ts
export async function getUsers() {
  'use cache'
  cacheLife('hours')
  return db.query('SELECT * FROM users')
}
```

- **Data-level**: cache a function that fetches data.
- **UI-level**: cache an entire component or page.

Arguments and captured closure values become part of the **cache key**, along
with a hash of the implementation and the Next.js version. Editing the code
invalidates the cache. This is content-addressed caching — the key is derived
from the code that produces the value.

Cached functions **cannot** access runtime APIs (`cookies()`, `headers()`,
`searchParams`). The restriction follows the call stack. Read those outside the
cached scope and pass values as arguments. This is a deliberate design: it
forces you to separate "what is cached" from "what depends on the request."

### Cache lifetimes

`cacheLife` sets three times:

- **stale** (client-side): how long the browser keeps the payload fresh.
- **revalidate** (server-side): when to trigger background regeneration.
- **expire**: when the entry is hard-deleted.

Built-in profiles: `default` (stale 5m, revalidate 15m, never expire),
`hours`, `days`, `weeks`, `max`. Nesting a short-lived cache inside one without
an explicit `cacheLife` fails the build.

### Tag-based invalidation

Two kinds of tags:

- **Explicit tags** — set by the developer with `cacheTag('products')`, or via
  `next: { tags: [...] }` on a `fetch`. Invalidated with `revalidateTag('my-tag')`
  or `updateTag('my-tag')`.
- **Soft tags** — auto-generated per route path, prefixed `_N_T_`. E.g.
  `/blog/hello` generates `_N_T_/layout`, `_N_T_/blog/layout`,
  `_N_T_/blog/hello/layout`, `_N_T_/blog/hello`. This is how `revalidatePath`
  works through the same tag system.

### What gets revalidated

Both the **HTML response and the RSC payload** are regenerated together from
the same component tree and stored in the same cache entry. This consistency is
critical: the RSC payload drives client-side navigation. If HTML and RSC get out
of sync, users see mismatched content during navigation.

### Multi-instance coordination

Revalidation events are local by default. For multiple instances behind a load
balancer, the cache handler API provides:

- `updateTags()` — called when `revalidateTag()` is invoked; write the
  invalidation to shared storage (Redis, DB).
- `refreshTags()` — called before each request; read shared storage for recent
  invalidations.

Graceful degradation: cache write failure → response still served, entry lost.
Cache read failure → return `undefined` (cache miss), route is rendered fresh.
"Cache failures result in degraded performance (stale content, extra renders),
not broken applications."

### Where cached content lives

- **Prerendered output**: HTML + RSC payload on disk or in platform storage
  behind a CDN.
- **Shared store**: per-instance in-memory by default; `use cache: remote` moves
  it to a durable handler (Redis, KV).
- **Browser**: the payload is included in the RSC for client navigation/prefetch,
  kept fresh for the `stale` window. Minimum 30-second stale time enforced by
  the client router.

### What Pony can learn

- **Content-addressed cache keys.** Deriving the cache key from a hash of the
  implementation + arguments is elegant: code changes automatically invalidate
  stale caches. A Pony framework could hash a handler's source or a version
  string into its cache key.
- **Separate the cache key from the request.** By forbidding runtime APIs inside
  cached scopes, Next.js forces clean separation of cached and per-request data.
  A Pony framework could make this a type-level guarantee: a `Cached` capability
  that does not have access to the request context.
- **Tags are a general invalidation primitive.** "Invalidate everything tagged
  `products`" is more useful than "invalidate this one URL." A Pony framework
  could expose a simple tag store (a `Set[String]` of invalidated tags per
  request/instance) that handlers consult.
- **Graceful degradation is a design principle.** Cache misses should never
  crash. A Pony framework's cache layer should return an option/none on miss and
  let the handler recompute, rather than propagating errors.

---

## 7. Performance optimization

### `next/image`

The Image component wraps `<img>` with automatic optimization:

- **Responsive `srcset`** generated from `deviceSizes` (default
  `[640, 750, 828, 1080, 1200, 1920, 2048, 3840]`) and `imageSizes`
  (`[32, 48, 64, 96, 128, 256, 384]`).
- **Format negotiation** via the `Accept` header — serves AVIF or WebP based on
  browser support.
- **Lazy loading** by default (`loading="lazy"`); `preload` for known LCP images.
- **Placeholder**: `blur` with an auto-generated `blurDataURL` for static
  imports, or a data URL for dynamic images.
- **Security by default**: `remotePatterns` (strict allowlist with protocol,
  hostname, port, pathname, query) replace the old loose `domains`. Qualities
  are allowlisted. `dangerouslyAllowLocalIP` and `dangerouslyAllowSVG` are
  opt-in with warnings. SVG is never resized; served with
  `Content-Disposition: attachment` and a CSP by default.
- **Disk cache** with LRU eviction, configurable size. The optimizer fetches up
  to 50 MB by default (`maximumResponseBody`).

The design philosophy: **the component does the right thing by default, and the
config tightens the allowlist.** Security options are named with a `dangerously`
prefix to signal risk.

### `next/font`

Built-in font loaders (Google Fonts, local files) that self-host fonts, generate
`@font-face` rules, and produce a `blurDataURL`-like fallback to prevent layout
shift (FOUC). Fonts are optimized at build time.

### `next/script`

Third-party script loading with strategies: `beforeInteractive`,
`afterInteractive` (default, lazy on hydration), `lazyOnload` (after route
change), `worker`. Controls *when* third-party code runs relative to
interactivity.

### Code splitting and lazy loading

- `next/dynamic` (or `React.lazy`) for client-side code splitting.
- Turbopack compiles dynamic imports lazily in dev (`turbopackLazyDynamicImports`).
- Server Components reduce the client bundle by keeping logic on the server.

### Prefetching

`<Link>` prefetches routes when they enter the viewport. Static routes are fully
prefetched; dynamic routes are skipped or partially prefetched (with
`loading.tsx`). Partial Prefetching (new default) fetches only the static parts
of each route's App Shell.

### What Pony can learn

- **Optimize the common case in the component, not the config.** `next/image`
  does the right thing (lazy, responsive, placeholder) with zero config. A Pony
  framework could ship an `Image` helper that emits correct `srcset`/`sizes`
  and lazy attributes by default.
- **Security defaults with named escapes.** `dangerouslyAllowSVG` is a lesson in
  API design: make the safe thing the default, and make the unsafe thing
  explicitly named and documented.
- **Prefetching is a navigation feature, not a separate system.** The
  `<Link>` component *is* the prefetch trigger. A Pony framework's link renderer
  could emit prefetch hints (HTTP `Link: <...>; rel=preload`) automatically.

---

## 8. Advanced features

### Metadata and SEO

- `generateMetadata` (a special export in `page`/`layout` files) returns
  `<head>` content: title, description, Open Graph, Twitter cards.
- `generateViewport` for viewport meta.
- File conventions for `robots.txt`, `sitemap.xml`, `favicon`, `icon`,
  `opengraph-image` — each can be a static file or a generated `route.ts`.
- **Bots and crawlers are served differently**: Next.js detects bot user agents,
  skips the static shell, and renders the page dynamically so metadata is in the
  initial HTML. This is a pragmatic concession — some crawlers cannot handle
  streamed metadata.

### Error handling

Two categories, two mechanisms:

- **Expected errors** (validation, failed requests): return a value, model as a
  return type. Use `useActionState` to display server-side form errors. Do not
  throw.
- **Uncaught exceptions**: throw. Caught by error boundaries — `error.tsx` files
  at any segment level, or `catchError` for component-level boundaries. Errors
  bubble to the nearest boundary. `global-error.tsx` is the root fallback and
  must define its own `<html>`/`<body>`.

Error boundaries do **not** catch errors in event handlers or async code — those
run after rendering. Handle those with `useState`/`useReducer`.

### Loading states and Suspense

- `loading.tsx` wraps the page in a `<Suspense>` boundary automatically.
- `<Suspense fallback={...}>` for granular boundaries around specific async
  components.
- **The rule**: the deeper the async work sits in the tree, the more of the page
  can be prerendered. A layout that awaits `params` at the top level cannot be
  prerendered; pass the params promise down and await it in a child inside a
  Suspense boundary.

### Streaming

Static and dynamic content are served in a single streaming HTTP response. The
server sends initial content first, then streams dynamic portions as they
resolve. This requires streaming-capable infrastructure (the rendering
philosophy guide is explicit that this is the trade-off for component-level
boundaries).

### Internationalization

`next/intl-config.js` for locale configuration, `locale` detection, and routing.
The `[locale]` dynamic segment pattern with runtime validation (`assertValidLocale`)
is the recommended approach.

### What Pony can learn

- **Two error channels: values and exceptions.** Expected errors as return
  values, bugs as thrown exceptions caught by boundaries. Pony's `Result`/
  `Maybe` types and its actor error isolation map well onto this.
- **Loading states are a structural feature, not an afterthought.** `loading.tsx`
  is just a file convention that becomes a Suspense boundary. A Pony framework
  could make "deferred rendering" a response primitive: return a stream with a
  fallback chunk.
- **The "deeper is better" rule for async work.** This is a concrete,
  teachable principle: push `await` as far down the component tree as possible
  so the static shell stays large. A Pony framework's docs should state this
  explicitly.

---

## 9. App Router vs Pages Router

| | Pages Router (legacy) | App Router (current) |
|---|---|---|
| Data fetching | `getServerSideProps`, `getStaticProps` | `fetch` / DB in the component |
| Rendering | Route-level static or dynamic | Component-level, streaming |
| Server state | Props drilling from a props function | Direct in Server Components |
| Mutations | API routes + client fetch | Server Actions (`use server`) |
| Layouts | `_app.js`, `_document.js` | Nested `layout.tsx` files |
| Caching | `revalidate` per page | `use cache` per function, tags |
| React version | Your `package.json` | Built-in React canary |

The App Router is the recommended path. The Pages Router is "still supported and
being improved" but gets no new rendering features. Migration is gradual — both
routers can coexist in one app.

The design lesson: **Next.js committed to a new model and let the old one age.**
They did not try to make `getStaticProps` do streaming. They built a new router
and moved on. For a Pony framework, this means: pick the rendering model you
believe in, build it well, and do not compromise it to match the old model.

---

## 10. Deployment

- **Vercel**: the optimized platform. Zero-config ISR, edge functions, image
  optimization, analytics. Next.js is built by Vercel and tuned for Vercel.
- **Self-hosting**: run `next build && next start` as a Node.js server. Docker
  image. Static export (`output: 'export'`) produces static HTML for sites with
  no server features.
- **Adapters**: a new system (Next.js 16) for platform partners. An adapter
  implements `modifyConfig`, `getCapabilities`, `onBuildComplete`. There is an
  **adapter test suite** as the contract for "functional fidelity" — if it
  passes, the platform is fully supported. "Performance fidelity" (PPR at CDN
  latency, ISR with sub-second propagation) is a spectrum.
- **Static export**: works for sites with no server features. Dynamic routes need
  `generateStaticParams` for all paths. No API routes, no ISR, no `use cache`.

### What Pony can learn

- **A test suite as the platform contract.** Next.js defines "functional
  fidelity" as passing an open test suite. A Pony framework could define a
  conformance test suite that any deployment target (Docker, bare metal, cloud)
  must pass. This is more honest than a compatibility matrix.
- **Static export as a first-class output.** A Pony compiler could emit a
  static site for routes that are fully prerenderable, and a server binary for
  the rest. The split is natural in a compiled language.

---

## 11. The source architecture, briefly

From `packages/next/src/server/`:

- `next-server.ts` — the server class: handles requests, dispatches to renderers.
- `render.tsx` / `app-render/` — the rendering pipeline: takes a route, renders
  Server Components, produces HTML + RSC payload, handles streaming.
- `route-kind.ts`, `route-definitions/`, `route-matches/` — the router: parses
  the filesystem into route definitions, matches requests to routes.
- `use-cache/` — the cache machinery: cache keys, handlers, revalidation.
- `response-cache/`, `resume-data-cache/` — caching for responses and for
  resuming interrupted renders.
- `stream-utils/`, `body-streams.ts` — streaming infrastructure.
- `async-storage/` — per-request context propagation (how `cookies()`,
  `headers()` work without prop drilling).
- `route-modules/` — per-route-type modules (app-render, route-handlers, etc.).
- `image-optimizer.ts`, `og/` — image optimization and OG image generation.

The architecture separates **routing** (which route?), **rendering** (what
output?), and **caching** (can we reuse prior output?). Each is a subsystem with
a clean interface. This is the structure a Pony framework should mirror: a
router actor, a renderer actor, a cache actor, composed by a server actor.

---

## 12. The five most important design lessons

### Lesson 1: Component-level rendering boundaries

The boundary between static and dynamic is at the component, not the route. A
page streams: static shell first, dynamic parts as they resolve. This is PPR.

**For Pony**: Make streaming responses a primitive. A handler returns a stream
of chunks, some ready now, some deferred. The framework resolves deferred chunks
concurrently (actors) and writes them as they complete.

### Lesson 2: Colocate data fetching with the view

No more `getStaticProps`/`getServerSideProps` split. You fetch in the component
that renders. `React.cache` deduplicates within a request. `Promise.all` for
parallel I/O. Preload functions start requests early.

**For Pony**: Let a handler query the DB and render in one function. Give each
request a scope where query results are memoized. Use actor concurrency for
parallel queries naturally.

### Lesson 3: Cache functions, not routes

`use cache` on a function with a `cacheLife` and optional `cacheTag`. Cache keys
are derived from the implementation hash + arguments. Tags enable invalidation
by name. Graceful degradation: cache misses recompute, never crash.

**For Pony**: Expose a cache capability keyed by a hash of the handler + args.
Provide a tag store for invalidation. Make cache miss a `Maybe`/`None`, not an
error.

### Lesson 4: Conventions remove boilerplate, but keep escape hatches

File-based routing, special file names (`page`, `layout`, `loading`, `error`,
`route`), method-named exports. Zero routing config for the common case. Full
control via `route.ts`, `proxy.ts`, segment config for the edge cases.

**For Pony**: Scan a directory for `.pony` files, derive routes from paths.
Special names map to special behaviors. But let any handler opt out and do
whatever it wants.

### Lesson 5: The framework should push complexity to the platform, not the app

Next.js's component-level rendering model transfers complexity into the hosting
platform (streaming, cache coordination, PPR shell delivery). The app code stays
simple: mark a function `use cache`, wrap dynamic parts in `<Suspense>`. The
infrastructure does the rest.

**For Pony**: Keep the framework's API surface small and declarative. Put the
hard parts (concurrent resolution, cache coordination, streaming) in the
framework's runtime, where they are tested once, not in every application.

---

## 13. What I could not determine

- **The exact Turbopack integration.** The source references Turbopack configs
  (`turbopackChunking`, `turbopackGc`, etc.) but the bundler itself is in a
  separate package and the build pipeline is complex. I did not trace the full
  compile path.
- **The RSC payload wire format.** The docs describe what it contains (rendered
  Server Component output, Client Component placeholders, props) but I did not
  find a spec for the serialization format itself.
- **Edge runtime limitations in detail.** The docs mention Web APIs only and
  shorter time limits, but the exact API surface differences between Node.js and
  Edge runtimes are not fully enumerated in the pages I read.
- **The `cacheHandlers` implementation.** The API (`get`, `set`, `updateTags`,
  `refreshTags`, `getExpiration`) is documented, but the actual default
  filesystem handler's implementation details (locking, atomicity) are in
  source I did not read line by line.
- **Migration tooling specifics.** Codemods exist for Pages→App Router and
  middleware→proxy, but I did not audit what they transform.

These gaps are noted honestly. The analysis above is grounded in the docs and
the directory structure of `packages/next`, not in guessing.