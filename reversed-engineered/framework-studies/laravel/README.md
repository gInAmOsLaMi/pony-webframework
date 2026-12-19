# Laravel: Architecture, Design Patterns, and Lessons for a Pony Web Framework

## Overview

Laravel is a PHP web application framework with expressive, elegant syntax. Created by Taylor Otwell and now maintained by a large community, it has become the most popular PHP framework in the world. This analysis extracts the architectural decisions, design patterns, and underlying wisdom from Laravel's documentation and source code, focusing on what can be learned and applied to a Pony web framework.

Laravel is a "progressive framework" — it grows with you. A beginner can build a simple app with a single route file and a view. A team can build enterprise-scale applications with service containers, queues, event sourcing, and database-agnostic ORMs. This duality is central to understanding every design decision in the framework.

**Sources studied:**
- Laravel 13.x official documentation (laravel.com/docs)
- `laravel/laravel` skeleton application (composer.json, bootstrap/app.php, routes/)
- `illuminate/*` source packages: container, routing, pipeline, support
- Application directory structure documentation
- Component documentation: Eloquent, Blade, Artisan, queues, events, validation, auth

---

## 1. MVC Architecture

### 1.1 The Request Lifecycle

Every request to a Laravel application follows a well-defined path through the framework:

```
Browser → public/index.php → Application bootstrap → 
HTTP Kernel → Service Providers → Router → Middleware → 
Controller → Response → Back through middleware → Browser
```

The entry point is `public/index.php`, which loads the Composer autoloader and retrieves the application instance from `bootstrap/app.php`. The application creates an instance of the service container (Laravel's IoC container) as its first action.

The HTTP kernel (`Illuminate\Foundation\Http\Kernel`) is the central processing hub. It defines an array of bootstrappers that run before the request is handled — these configure error handling, logging, environment detection, and other pre-request tasks. The kernel is also responsible for passing the request through the application's middleware stack.

The kernel's `handle` method signature is simple: it receives a `Request` and returns a `Response`. Think of the kernel as a big black box that represents your entire application. Feed it HTTP requests and it gets back HTTP responses.

**The lifecycle has five stages:**
1. **First Steps** — Bootstrap the application and load service providers
2. **Service Providers** — Register all container bindings, bootstrapping core services
3. **Routing** — Dispatch the request to the router, which finds a matching route
4. **Middleware** — Run route-specific and global middleware layers
5. **Finishing Up** — The response travels back through middleware and is sent to the browser

**Why this matters for Pony:** Pony's actor model means the "request lifecycle" is not a linear stack of function calls but a series of message-passing interactions between actors. The kernel's `handleRequest(Request): Response` contract maps naturally to a Pony actor that receives a message containing the request and returns a message containing the response. The bootstrapping phase maps to actor initialization. The key insight is that the lifecycle is a **pipeline with a defined entry and exit contract**, not an open-ended call stack.

### 1.2 The Service Container

Laravel's service container is the backbone of the framework. It is a class that manages class dependencies and performs dependency injection.

The container does three things:
1. **Bind** — Register how to create a class (bind, singleton, scoped, instance)
2. **Resolve** — Create and return an instance of a requested class (make, get)
3. **Inject** — Automatically pass dependencies into constructors or method parameters

The container's source code (`illuminate/container/Container.php`) is a single class with roughly 1900 lines. It maintains these key data structures:
- `$bindings` — An array of registered bindings, each with a `concrete` resolver and a `shared` flag
- `$instances` — An array of resolved singleton instances
- `$aliases` — Type aliases mapping short names to full class names
- `$contextual` — A map for contextual bindings (different implementations for different consumers)
- `$extenders` — Closures that modify objects after they are resolved
- `$tags` — Named groups of bindings that can be resolved together

**Zero Configuration Resolution.** The container can automatically resolve a class if it has no dependencies or only depends on other concrete classes. This means you can type-hint a dependency in a controller constructor and the container will resolve it without any configuration. The container uses PHP's reflection API to inspect constructor parameters and resolve each one recursively.

**Binding types:**
- `bind()` — Register a binding that is re-resolved on each request
- `singleton()` — Register a binding that is only resolved once and cached
- `scoped()` — Register a binding that persists for the duration of a request/job lifecycle
- `instance()` — Register an existing object instance

**Contextual binding** is a powerful feature. It allows you to inject different implementations into different classes that depend on the same interface:

```php
$this->app->when(PhotoController::class)
    ->needs(Filesystem::class)
    ->give(function () {
        return Storage::disk('local');
    });
```

The container resolves contextual bindings by maintaining a `$buildStack` — a stack of class names currently being resolved. When resolving a dependency, the container checks the contextual bindings map against the current class on the build stack.

**Why this matters for Pony:** Pony has no reflection. The container's reflection-based resolution is impossible in Pony. However, the core pattern — **a registry that maps type names to factory functions** — is directly applicable. A Pony container would be a trait or class that holds `Map[String, (Env): Any ref]` for bindings and `Map[String, Any ref]` for singletons. The `build` method would require the developer to register each type explicitly, since there is no reflection to inspect constructors.

The container's `extend` method (which allows decorating resolved objects) maps to Pony's `ref` capability — a resolved object can be passed through a decorator before being returned to the consumer. The `resolving` callback pattern maps to Pony behaviors: before a value is returned from the container, a behavior can inspect and modify it.

**Contextual binding is particularly interesting for Pony.** In a framework with multiple implementations of the same trait (e.g., different storage drivers), contextual binding lets you specify which implementation each consumer receives. In Pony, this could be modeled as a registry that maps `(consumer_type, interface_type)` pairs to implementations.

### 1.3 Service Providers

Service providers are the central place of all Laravel application bootstrapping. Every major feature — the database, queues, validation, routing — is bootstrapped by a service provider.

A service provider extends `Illuminate\Support\ServiceProvider` and has two methods:
- `register()` — Bind things into the service container. **Only bind things here.** Never register event listeners, routes, or any other functionality.
- `boot()` — Called after all other service providers have been registered. Use this for registering view composers, event listeners, routes, or anything that depends on other services.

The two-phase registration is critical. During `register()`, you can only make container bindings. During `boot()`, you can use anything that was registered. This ordering guarantee is what makes the system work — without it, providers would depend on services that haven't been registered yet.

**Deferred providers** optimize performance. If a provider only registers bindings and nothing else, you can mark it as `DeferrableProvider` and implement a `provides()` method returning the service names it provides. Laravel will not load the provider on every request — only when one of its services is actually requested. This reduces the per-request overhead of loading dozens of providers.

**Why this matters for Pony:** The two-phase registration pattern maps well to Pony's initialization model. Pony actors are initialized in a specific order (supervisors start their children), so the "register then boot" pattern could be encoded as:
1. A `register` phase where the application creates all its actor references and wires up message channels
2. A `boot` phase where each actor is told to start processing, knowing that all dependencies exist

The deferred provider pattern is directly applicable: in Pony, loading a module has a cost (compilation, memory). A "deferred" registration system where providers are only loaded when their services are first needed would reduce startup time for large applications.

### 1.4 Facades

Facades are static proxies to underlying classes in the service container. They provide a terse, expressive syntax:

```php
use Illuminate\Support\Facades\Cache;

Cache::get('key');
```

Behind the scenes, `Cache` is a class that extends `Illuminate\Support\Facades\Facade` and implements a single method:

```php
protected static function getFacadeAccessor(): string
{
    return 'cache';
}
```

When you call `Cache::get(...)`, the facade's `__callStatic` magic method resolves the `'cache'` binding from the service container and calls `get()` on the resolved object.

Facades are testable because they use dynamic method resolution. In tests, you can swap the underlying implementation:

```php
Cache::shouldReceive('get')
    ->with('key')
    ->andReturn('value');
```

**The lesson:** Facades trade explicitness for terseness. The documentation warns about "scope creep" — because facades don't require injection, it's easy to let classes grow and use many facades. With dependency injection, a large constructor is visual feedback that your class is too large. With facades, that feedback is absent.

**Real-time facades** are a clever extension. By prefixing a namespace with `Facades\`, any class can be used as a facade. This is useful for method-level dependency injection without changing the method signature:

```php
use Facades\App\Contracts\Publisher;

class Podcast extends Model
{
    public function publish(): void
    {
        $this->update(['publishing' => now()]);
        Publisher::publish($this); // Resolved from container
    }
}
```

**Why this matters for Pony:** Pony has no static methods on classes (only on `trait` companion objects, which are limited). Facades as they exist in PHP are not directly portable. However, the **pattern behind facades** — a global registry that provides shorthand access to services — is applicable. A Pony equivalent would be a module-level function that looks up a service from a global (or actor-held) registry. The testability concern is real: in Pony, you'd need a way to swap the registry's contents during testing, which maps to a test-only behavior that replaces the registry's actor.

The deeper lesson is about **API design trade-offs**. Laravel offers both facades (terse, implicit) and dependency injection (verbose, explicit). The framework doesn't force one over the other. A Pony framework should offer both: explicit injection for constructors, and a registry-based shorthand for quick access in closures and route handlers.

---

## 2. Routing

### 2.1 Route Definitions

Laravel's router (`Illuminate\Routing\Router`) supports multiple ways to define routes:

```php
// Closures
Route::get('/', function () { return view('welcome'); });

// Controller actions
Route::get('/user/{id}', [UserController::class, 'show']);

// Invokable controllers
Route::get('/user/{id}', ShowUser::class);

// Resource routes (generates index, create, store, show, edit, update, delete)
Route::resource('photos', PhotoController::class);

// Fallback (catches all unmatched routes)
Route::fallback(function () { return view('404'); });
```

The router supports eight HTTP verbs: GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS, QUERY. The `any()` method registers a route for all verbs.

Routes are defined in `routes/web.php` (stateful, session-based) and optionally `routes/api.php` (stateless, token-based). The `bootstrap/app.php` file configures which route files to load and which middleware groups to apply.

### 2.2 Route Parameters and Constraints

Routes capture URI segments as parameters:

```php
Route::get('/post/{id}', function (string $id) { ... });
Route::get('/post/{id?}', function (string $id = 'default') { ... }); // Optional
```

Parameters can be constrained with regular expressions:

```php
Route::get('/user/{id}', function ($id) { ... })->where('id', '[0-9]+');
```

Or with shorthand patterns:

```php
Route::pattern('id', '[0-9]+'); // Global pattern for all routes
```

The router also supports **route model binding** — automatically resolving Eloquent models from route parameters. This is done via implicit binding (the model class is resolved from the parameter name) or explicit binding (you register a custom resolver).

**Why this matters for Pony:** Pony has no regex in the standard library. Route parameter constraints would need to be implemented with string matching or a simple pattern DSL. The model binding pattern is interesting: in Pony, you'd have a registry that maps parameter names to types, and the router would use that registry to resolve parameters. This is a form of dependency injection at the routing layer.

### 2.3 Route Groups

Route groups share attributes across multiple routes:

```php
Route::prefix('admin')->middleware(['auth', 'verified'])->group(function () {
    Route::get('/dashboard', function () { ... });
    Route::get('/users', [UserController::class, 'index']);
});
```

Groups can share: URI prefixes, middleware, controllers, subdomains, and name prefixes. The router maintains a `$groupStack` — a stack of attribute arrays. When a route is created inside a group, the router merges the group's attributes with the route's attributes.

The merge logic is in `RouteGroup::merge()`, which intelligently combines prefixes, middleware, and other attributes. Middleware arrays are merged (appended), while string attributes like prefixes are concatenated.

### 2.4 Route Caching

For production, Laravel caches routes to a file (`bootstrap/cache/routes.php`). The `php artisan route:cache` command compiles all route definitions into a single PHP file that returns an array. When the cached file exists, the router loads routes from it instead of executing the route definition files. This eliminates the overhead of parsing route files on every request.

The `CompiledRouteCollection` class handles loading pre-compiled routes. It stores both the compiled route data and any attribute bindings.

**Why this matters for Pony:** The route caching pattern is directly applicable. A Pony framework could have a "compile routes" step that serializes route definitions into a binary format (Pony's `Serialize` trait or a custom format). At startup, the framework loads the compiled routes instead of re-parsing them. This is especially valuable in Pony because the actor model means each request may be handled by a different actor, and route lookup should be fast.

### 2.5 Fallback Routes and Error Pages

Laravel's `Route::fallback()` registers a handler for any request that doesn't match a defined route. The fallback route receives all the features of the web middleware group (session, CSRF, cookies) and can return any response.

The router implements fallback as a special route with a wildcard URI pattern:

```php
public function fallback($action)
{
    $placeholder = 'fallbackPlaceholder';
    return $this->addRoute('GET', "{{$placeholder}}", $action)
        ->where($placeholder, '.*')->fallback();
}
```

This is elegant: the fallback is just a route that matches everything. The `.*` regex ensures it matches any URI.

---

## 3. Blade Templates

### 3.1 How Blade Works

Blade is Laravel's templating engine. It compiles templates to plain PHP with zero overhead. Blade directives (`@if`, `@foreach`, `@auth`, `@can`) are converted to their PHP equivalents during compilation.

Blade templates use `.blade.php` extension and are stored in `resources/views`. The `{{ }}` syntax echoes data with automatic HTML entity encoding to prevent XSS:

```blade
<div>{{ $name }}</div>
{{-- Output: &lt;script&gt;alert('xss')&lt;/script&gt; --}}
```

For unescaped output, use `{!! $var !!}`. For JSON in JavaScript contexts, use `Js::from($data)` which safely encodes for JavaScript.

### 3.2 Template Inheritance and Components

Blade supports two approaches to layouts:

**Template inheritance:**
```blade
{{-- layouts/app.blade.php --}}
<html><head><title>@yield('title')</title></head>
<body>@yield('content')</body></html>

{{-- pages/about.blade.php --}}
@extends('layouts.app')
@section('title', 'About Us')
@section('content')<h1>About</h1>@endsection
```

**Components (preferred):**
```blade
{{-- components/layouts/app.blade.php --}}
<html><head><title>{{ $title }}</title></head>
<body>{{ $slot }}</body></html>

{{-- Usage --}}
<x-layouts.app title="About Us">
    <h1>About</h1>
</x-layouts.app>
```

Components are the modern approach. They support:
- **Anonymous components** — Single Blade files in `resources/views/components/`
- **Class-based components** — Full PHP classes with `render()` method
- **Slots** — Named and default content areas (`{{ $slot }}`, `{{ $header }}`)
- **Scoped slots** — Slots that can access variables from the component's scope
- **Attribute merging** — Components can accept and merge HTML attributes

### 3.3 Blade Directives

Blade provides clean shortcuts for common PHP patterns:

```blade
@if($user)->isAdmin()
    Admin panel
@endif

@foreach($users as $user)
    {{ $user->name }}
@endforeach

@auth
    {{ Auth::user()->name }}
@endauth

@guest
    <a href="/login">Login</a>
@endguest

@can('update', $post)
    <a href="/post/{{ $post->id }}/edit">Edit</a>
@endcan
```

Custom directives can be defined:

```php
Blade::directive('datetime', function ($expression) {
    return "<?php echo {$expression}->format('m/d/Y H:i'); ?>";
});
```

Custom conditionals:

```php
Blade::if('admin', function () {
    return auth()->check() && auth()->user()->isAdmin();
});
```

Then in templates: `@admin ... @endadmin`

### 3.4 Stacks

Stacks let you push content from child templates to be rendered in a layout:

```blade
{{-- In a child template --}}
@push('scripts')
    <script src="analytics.js"></script>
@endpush

{{-- In the layout --}}
<head>
    @stack('scripts')
</head>
```

Stacks solve the problem of "how do I add page-specific scripts/styles to a layout without modifying the layout template."

**Why this matters for Pony:** Blade's compilation-to-PHP model is impossible in Pony (Pony compiles to machine code, not PHP). However, the **template engine design patterns** are applicable:

1. **Separation of template and logic** — Templates should be declarative, not contain business logic. A Pony template system should accept data structures and produce HTML, with no access to the application's internals.

2. **Automatic escaping** — The `{{ }}` auto-escaping is a security feature that should be the default. A Pony template system should escape all interpolated values by default, with an explicit opt-out for trusted HTML.

3. **Component model** — Blade's component system (anonymous and class-based) maps well to Pony's type system. A Pony component could be a function that takes typed props and returns a typed view tree. The slot system maps to Pony's `Foldable` or iterator patterns — a slot is a closure that receives no arguments and produces content.

4. **The compiler pattern** — Blade compiles templates once and caches the result. A Pony template system should do the same: parse the template at build time (or first use), generate a function that produces the HTML, and cache it. This is a form of "compile-time template processing" that fits Pony's ahead-of-time compilation model.

---

## 4. Eloquent ORM

### 4.1 The Active Record Pattern

Eloquent is Laravel's ORM, implementing the Active Record pattern. Each database table has a corresponding "Model" class that extends `Illuminate\Database\Eloquent\Model`. Models represent both the row and the table's operations:

```php
class User extends Model
{
    protected $fillable = ['name', 'email', 'password'];
    
    public function posts(): HasMany
    {
        return $this->hasMany(Post::class);
    }
}

// Usage
$user = User::find(1);
$user->name = 'Tim';
$user->save();

$users = User::where('active', true)->orderBy('created_at', 'desc')->get();
```

The Active Record pattern puts database access logic inside the model itself, rather than in a separate data mapper or repository. This is a deliberate choice: it keeps the code close to the data and reduces boilerplate. The trade-off is that models can become "fat" if business logic is placed in them.

### 4.2 Relationships

Eloquent supports five relationship types:

1. **hasOne** — One-to-one (User has one Profile)
2. **hasMany** — One-to-many (User has many Posts)
3. **belongsTo** — Inverse of hasMany (Post belongs to User)
4. **belongsToMany** — Many-to-many (User has many Roles, Role has many Users)
5. **morphTo/morphMany/morphToMany** — Polymorphic relationships (A comment can belong to both a Post and a Video)

Relationships are defined as methods on the model:

```php
class Post extends Model
{
    public function comments(): HasMany
    {
        return $this->hasMany(Comment::class);
    }
    
    public function author(): BelongsTo
    {
        return $this->belongsTo(User::class, 'user_id');
    }
    
    public function tags(): BelongsToMany
    {
        return $this->belongsToMany(Tag::class);
    }
}
```

The return type hint (`HasMany`, `BelongsTo`, etc.) is important — it tells the IDE and static analysis tools what type the relationship returns. At runtime, calling `$post->comments` returns a `Collection` of `Comment` models.

**Eager loading** prevents the N+1 query problem. Instead of running a separate query for each related model, you load all related models in one query:

```php
// N+1 problem: 1 query for posts + N queries for each post's comments
$posts = Post::all();
foreach ($posts as $post) {
    echo $post->comments->count(); // Triggers a query per post
}

// Eager loading: 2 queries total (one for posts, one for all comments)
$posts = Post::with('comments')->get();
```

Laravel can prevent lazy loading in production by calling `Model::preventLazyLoading()` in development. This throws an exception if a relationship is accessed without being eager-loaded, forcing developers to be explicit.

**Why this matters for Pony:** Pony has no reflection, so Eloquent's magic (resolving relationships from method names, inferring table names) is impossible. However, the **relationship pattern** is applicable. A Pony ORM could use explicit relationship declarations:

```pony
class Post is Model
  var comments: Array[Comment] = []
  
  fun comments(): This->CommentsReader =>
    CommentsReader(this)
```

The query builder pattern (fluent, chainable methods that build up a query) is directly portable to Pony. Each method returns a new query builder instance (or modifies the existing one via `ref`), and the final `get()` or `first()` executes the query.

### 4.3 Query Scopes

Scopes are reusable query constraints. **Local scopes** are methods on the model:

```php
class Post extends Model
{
    public function scopePopular($query)
    {
        return $query->where('views', '>', 100);
    }
}

$posts = Post::popular()->get();
```

**Global scopes** are applied to all queries for a model:

```php
class Post extends Model
{
    protected static function booted()
    {
        static::addGlobalScope('published', function ($query) {
            $query->where('published', true);
        });
    }
}
```

Laravel 13 introduced the `#[Scope]` attribute for local scopes, moving from method-name convention to explicit attribute-based registration.

### 4.4 Migrations

Migrations provide version control for database schemas. They are PHP classes with `up()` and `down()` methods:

```php
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('posts', function (Blueprint $table) {
            $table->id();
            $table->string('title');
            $table->text('body');
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('posts');
    }
};
```

The Schema builder provides a database-agnostic API. The same migration works on MySQL, PostgreSQL, SQLite, and SQL Server. Column types like `$table->string()`, `$table->integer()`, `$table->json()` are translated to the appropriate SQL for each database driver.

**Why this matters for Pony:** The migration pattern is directly applicable. A Pony framework could have a migration system where migrations are defined as data structures (not code), and a runner applies them. The database-agnostic schema builder is valuable — Pony's `dbquery` package could benefit from an abstraction layer that generates SQL for different databases.

### 4.5 Events and Observers

Eloquent models fire events at key lifecycle points: `retrieving`, `retrieved`, `saving`, `saved`, `creating`, `created`, `updating`, `updated`, `deleting`, `deleted`. You can listen to these events via closures or observers:

```php
Post::saving(function ($post) {
    $post->slug = Str::slug($post->title);
});

class PostObserver
{
    public function created(Post $post): void
    {
        Cache::forget('latest_posts');
    }
    
    public function deleted(Post $post): void
    {
        $post->comments()->delete();
    }
}

Post::observe(PostObserver::class);
```

**Why this matters for Pony:** The event/observer pattern maps to Pony behaviors. A model could have a set of behaviors that are notified when the model's state changes. This is similar to the observer pattern in GUI frameworks — the model doesn't know about the observers, but the observers know about the model.

---

## 5. Middleware

### 5.1 The Middleware Pattern

Middleware filter HTTP requests entering the application. Each middleware examines the request, optionally rejects it, or passes it deeper into the application:

```php
class EnsureTokenIsValid
{
    public function handle(Request $request, Closure $next): Response
    {
        if ($request->input('token') !== 'my-secret-token') {
            return redirect('/home');
        }

        return $next($request);
    }
}
```

Middleware can perform work before passing the request deeper (before the request is handled), after the request is handled (after the response is generated), or both.

### 5.2 Global vs Route Middleware

**Global middleware** runs on every request. It's registered in `bootstrap/app.php`:

```php
->withMiddleware(function (Middleware $middleware): void {
    $middleware->append(EnsureTokenIsValid::class);
})
```

**Route middleware** is assigned to specific routes or groups:

```php
Route::get('/profile', function () { ... })->middleware('auth');

Route::middleware(['auth', 'verified'])->group(function () {
    Route::get('/dashboard', function () { ... });
});
```

Laravel includes predefined `web` and `api` middleware groups that are automatically applied to `routes/web.php` and `routes/api.php`.

### 5.3 Middleware Priorities

When middleware are assigned to a route from multiple sources (global, group, route), Laravel needs to determine their execution order. The `priority` method lets you specify the order:

```php
->withMiddleware(function (Middleware $middleware): void {
    $middleware->priority([
        \Illuminate\Foundation\Http\Middleware\HandlePrecognitiveRequests::class,
        \Illuminate\Cookie\Middleware\EncryptCookies::class,
        // ...
    ]);
})
```

Middleware not in the priority list run in the order they were added.

### 5.4 Terminable Middleware

Middleware can define a `terminate` method that runs after the response is sent to the browser. This is useful for tasks that shouldn't block the response:

```php
class TerminatingMiddleware
{
    public function handle(Request $request, Closure $next): Response
    {
        return $next($request);
    }

    public function terminate(Request $request, Response $response): void
    {
        // Log, cleanup, etc.
    }
}
```

**Why this matters for Pony:** The middleware pattern is directly applicable to Pony. A Pony middleware could be a trait or behavior that wraps a handler. The `$next` closure pattern maps to Pony's `BoxAny` or a typed handler chain. The terminable middleware pattern maps to Pony's `notify` — after the response is sent, a notification can trigger cleanup work.

The pipeline implementation (`Illuminate\Pipeline\Pipeline`) is worth studying. It uses `array_reduce` to build a chain of closures, where each closure wraps the next. The final destination is the innermost closure. This is the "onion" model of middleware — each layer wraps the layer inside it.

In Pony, this could be modeled as a chain of actors, each passing messages to the next, with the final actor producing the response. Or, more idiomatically, as a series of function compositions where each function takes a handler and returns a new handler.

---

## 6. Authentication and Authorization

### 6.1 Authentication

Laravel's authentication system is built on two concepts:

**Guards** define how users are authenticated for each request. The default `web` guard uses session-based authentication. The `api` guard uses token-based authentication (Laravel Sanctum).

**Providers** retrieve users from storage. The default `database` provider retrieves users from the database.

The configuration is in `config/auth.php`:

```php
'guards' => [
    'web' => [
        'driver' => 'session',
        'provider' => 'users',
    ],
],

'providers' => [
    'users' => [
        'driver' => 'eloquent',
        'model' => App\Models\User::class,
    ],
],
```

Authentication methods:
- `Auth::attempt($credentials)` — Attempt to authenticate with credentials
- `Auth::login($user)` — Log in a given user instance
- `Auth::loginUsingId($id)` — Log in by user ID
- `Auth::logout()` — Log out the current user

Protecting routes is done via middleware:

```php
Route::middleware('auth')->group(function () {
    Route::get('/dashboard', function () { ... });
});
```

### 6.2 Authorization

Laravel provides two authorization approaches:

**Gates** are closures defined in `AppServiceProvider`:

```php
Gate::define('update-post', function (User $user, Post $post) {
    return $user->id === $post->user_id;
});
```

Gates are checked via the `Gate` facade:

```php
if (Gate::allows('update-post', $post)) {
    // ...
}
```

**Policies** organize authorization logic per model:

```php
class PostPolicy
{
    public function update(User $user, Post $post): bool
    {
        return $user->id === $post->user_id;
    }
}
```

Policies are checked via the user model:

```php
if ($user->can('update', $post)) {
    // ...
}
```

Or via middleware:

```php
Route::put('/post/{post}', function (Post $post) { ... })
    ->can('update', 'post');
```

**Why this matters for Pony:** The guard/provider separation is a clean architecture pattern. In Pony, you could have a `Guard` trait that defines the authentication interface, and different implementations (session-based, token-based, etc.). The provider pattern maps to a registry of user retrieval strategies.

The gate/policy pattern maps to Pony's trait system. A `CanAuthorize` trait could define the authorization interface, and models could implement it with different strategies. The `can()` method on the user model is a form of "capability query" — asking "can this user perform this action on this resource?"

---

## 7. Artisan CLI

### 7.1 How Artisan Works

Artisan is Laravel's command-line interface. It's built on Symfony's Console component. The `artisan` script in the project root is the entry point.

Artisan commands are classes in `app/Console/Commands` (or any directory registered via `withCommands()`). Each command has a `signature` (the command name and arguments) and a `handle()` method:

```php
class SendEmails extends Command
{
    protected $signature = 'emails:send {user}';
    protected $description = 'Send emails to a user';

    public function handle(): void
    {
        $user = User::find($this->argument('user'));
        // ...
    }
}
```

Commands can be registered automatically by placing them in the `app/Console/Commands` directory, or manually via `withCommands()`.

### 7.2 Code Generation

Artisan provides `make:` commands for generating boilerplate code:

```bash
php artisan make:controller UserController
php artisan make:model Post -mf  # Model, migration, factory
php artisan make:resource PostResource
php artisan make:policy PostPolicy
php artisan make:request StorePostRequest
php artisan make:middleware EnsureTokenIsValid
php artisan make:job ProcessPodcast
php artisan make:event OrderShipped
php artisan make:listener SendShipmentNotification
php artisan make:notification OrderShipped
```

The `make:` commands use "stub" files — templates with placeholders that are filled in with the user's input. Stubs can be published and customized via `php artisan stub:publish`.

### 7.3 Database Operations

Artisan provides commands for database operations:

```bash
php artisan migrate              # Run pending migrations
php artisan migrate:rollback     # Rollback the last migration
php artisan migrate:fresh        # Drop all tables and run all migrations
php artisan make:migration       # Create a new migration
php artisan make:seeder          # Create a seeder class
php artisan db:seed              # Run database seeders
```

### 7.4 Queue Workers and Scheduling

```bash
php artisan queue:work           # Start a queue worker
php artisan queue:listen         # Start a queue worker (restarts on change)
php artisan schedule:run         # Run scheduled tasks
php artisan schedule:list        # List scheduled tasks
```

**Why this matters for Pony:** The Artisan CLI pattern is directly applicable. A Pony framework could have a CLI tool that generates boilerplate code, runs migrations, and manages queue workers. The stub-based code generation pattern maps to Pony's template system — a template with placeholders that are filled in at generation time.

The command registration pattern (auto-discovery from a directory) is useful. In Pony, you could have a registry that scans a directory for modules matching a naming convention and registers them as available commands.

---

## 8. Other Key Features

### 8.1 Validation

Laravel's validation system provides multiple approaches:

**Request validation** (inline):
```php
$validated = $request->validate([
    'title' => 'required|max:255',
    'body' => 'required',
]);
```

**Form Request validation** (dedicated class):
```php
class StorePostRequest extends FormRequest
{
    public function rules(): array
    {
        return [
            'title' => 'required|max:255',
            'body' => 'required',
        ];
    }
}
```

**Custom rules** (rule objects):
```php
class UniqueUppercase implements ValidationRule
{
    public function validate(string $attribute, mixed $value, Closure $fail): void
    {
        if (strtoupper($value) !== $value) {
            $fail('The :attribute must be uppercase.');
        }
    }
}
```

The validation system supports:
- Conditional rules (`required_if`, `exclude_if`)
- Nested array validation (`photos.*.name`)
- Database rules (`exists`, `unique`)
- Custom error messages and attribute names
- Language files for localization

### 8.2 Events and Listeners

Laravel implements the observer pattern with events and listeners:

```php
// Event
class OrderShipped
{
    use Dispatchable, SerializesModels;

    public function __construct(public Order $order) {}
}

// Listener
class SendShipmentNotification
{
    public function handle(OrderShipped $event): void
    {
        mail()->to($event->order->user->email, 'Shipped!');
    }
}

// Dispatch
OrderShipped::dispatch($order);
```

Listeners can implement `ShouldQueue` to be processed asynchronously:

```php
class SendShipmentNotification implements ShouldQueue
{
    // This listener will be queued
}
```

**Why this matters for Pony:** The event/listener pattern maps to Pony behaviors. An event could be a message sent to an event bus actor, which then dispatches it to registered listeners. The `ShouldQueue` pattern maps to sending the event to a queue actor instead of processing it immediately.

### 8.3 Queues and Jobs

Laravel queues move time-intensive tasks to background processing:

```php
class ProcessPodcast implements ShouldQueue
{
    public function handle(Podcast $podcast, User $user): void
    {
        // Process the podcast
    }
}

// Dispatch
ProcessPodcast::dispatch($podcast, $user);

// Or with delay
ProcessPodcast::dispatch($podcast, $user)->delay(now()->addMinutes(10));
```

Jobs support:
- Dependency injection (the container resolves dependencies in `handle()`)
- Failed job handling
- Job chaining
- Job batching
- Rate limiting
- Unique jobs (prevent duplicate dispatch)

### 8.4 Testing

Laravel integrates with PHPUnit and Pest for testing:

```php
class ExampleTest extends TestCase
{
    public function test_example_works(): void
    {
        $response = $this->get('/');
        $response->assertStatus(200);
    }

    public function test_can_create_post(): void
    {
        $response = $this->post('/posts', [
            'title' => 'Test Post',
            'body' => 'Content',
        ]);
        
        $response->assertRedirect('/posts');
        $this->assertDatabaseHas('posts', ['title' => 'Test Post']);
    }
}
```

Laravel provides testing helpers for:
- HTTP assertions (`assertStatus`, `assertSee`, `assertJson`)
- Database assertions (`assertDatabaseHas`, `assertDatabaseCount`)
- Event assertions (`Event::fake()`, `assertDispatched`)
- Queue assertions (`Queue::fake()`, `assertPushed`)
- Authentication (`actingAs($user)`)

---

## Key Design Lessons for a Pony Web Framework

### Lesson 1: The Container as a Type Registry, Not a Reflection Engine

Laravel's container uses reflection to auto-resolve dependencies. Pony has no reflection. The lesson is not "use reflection" but "have a central registry that maps types to factories." In Pony, this would be an explicit registration system:

```pony
container.bind[Database](Env => Database)
container.singleton[Cache](Env => RedisCache)
```

The container becomes a typed map from interfaces to factory functions. The `make` method returns the resolved instance. The key insight is that **dependency injection is a pattern, not a mechanism**. The mechanism (reflection, code generation, manual registration) can vary, but the pattern (declare what you need, get it injected) remains.

### Lesson 2: Two-Phase Initialization Prevents Circular Dependencies

Laravel's service providers have `register()` and `boot()` phases. During `register()`, you can only make bindings. During `boot()`, you can use anything. This ordering guarantee prevents circular dependencies.

In Pony, this maps to actor initialization: first create all actor references and message channels, then start the actors. The framework should enforce this ordering — a "boot" method that is called after all actors are created but before they start processing.

### Lesson 3: Middleware as a Pipeline, Not a Stack

Laravel's middleware is implemented as a pipeline (the "onion" model), not a stack. Each middleware wraps the next, and the request passes through layers from outside to inside, then the response passes back through from inside to outside.

In Pony, this could be modeled as a chain of function compositions:

```pony
type Middleware = (Request, Next) => Response

let pipeline: Middleware = compose(auth, csrf, logging, handler)
```

Each middleware is a function that takes the request and a "next" handler, and returns a response. The pipeline is built by composing these functions.

### Lesson 4: Conventions Reduce Configuration

Laravel's conventions (snake_case plural table names, `App\Models` namespace, `routes/web.php` for web routes) mean that developers don't have to configure everything. The framework "just works" with sensible defaults.

In Pony, the framework should have conventions that reduce boilerplate:
- Default directory structure for routes, models, controllers
- Naming conventions that allow auto-discovery
- Sensible defaults that can be overridden

The Pony framework's current structure (`webapp`, `webserver`, `http`, `templates`) already follows this principle. The lesson is to extend it: every convention should be documented, and every override should be straightforward.

### Lesson 5: The Framework Should Be a Library of Composable Parts

Laravel is not a monolith. It's a collection of packages (`illuminate/*`) that can be used independently. The `illuminate/container` package can be used without the router. The `illuminate/events` package can be used without the database.

The Pony framework's package structure (`http`, `templates`, `webserver`, `webauth`, `dbquery`) already follows this principle. The lesson is to keep it that way: each package should have a single reason to change, and packages should depend only on packages below them.

### Lesson 6: Explicit Over Implicit for Performance-Critical Paths

Laravel's facades are implicit — they look like static methods but are actually container lookups. This is fine for development, but it adds overhead. For performance-critical paths, Laravel provides explicit alternatives (dependency injection, direct container access).

In Pony, the framework should offer both: implicit conveniences for development speed, and explicit paths for production performance. The container's `make()` method is explicit. Route handlers that type-hint dependencies are explicit. The framework should encourage explicit resolution in hot paths.

### Lesson 7: Errors Should Be First-Class

Laravel's validation system returns error messages as data, not exceptions. The `MessageBag` class collects errors and makes them available to the view layer. This separates "what went wrong" from "how to display it."

In Pony, validation should return a `Result[ValidatedData, ValidationErrors]` type, not throw exceptions. The errors should be structured data that the view layer can format. This keeps error handling explicit and type-safe.

### Lesson 8: The Framework Should Have a Story for Testing

Laravel's testing story is comprehensive: HTTP testing, database testing, event testing, queue testing, facade mocking. Every feature has a testing story.

The Pony framework should have testing tools for every feature:
- A test client that sends HTTP requests and asserts responses
- A test database that can be seeded and reset
- A test event bus that records dispatched events
- A test queue that records pushed jobs

### Lesson 9: Documentation Is Part of the Framework

Laravel's documentation is comprehensive, well-organized, and includes examples for every feature. The documentation is not an afterthought — it's a core part of the framework's design.

The Pony framework should have documentation that is:
- Organized by feature, not by package
- Include runnable examples
- Explain the "why" behind design decisions
- Be versioned alongside the code

---

## What Cannot Be Determined

1. **Performance characteristics under load.** Laravel's documentation describes features but doesn't provide benchmark data. The actual performance of the container, router, and Eloquent under high concurrency would need empirical testing.

2. **Real-world maintenance burden.** The documentation describes how to build features, but not how to maintain large applications over years. The "fat model" problem, the complexity of service provider ordering, and the debugging difficulty of magic (facades, Eloquent relationships) are known pain points but not documented as such.

3. **The actual cost of the container.** The container's reflection-based resolution is powerful but has overhead. The documentation doesn't quantify this overhead. In a Pony framework, the container would be a simple map lookup, so the comparison is not direct.

4. **How Laravel handles extreme scale.** The documentation mentions scaling to "hundreds of millions of requests per month" but doesn't describe the architectural patterns used. The actual production architecture would need to be studied from case studies.

5. **The migration path between Laravel versions.** Laravel evolves (Laravel 13 is current), and the documentation doesn't always explain how to migrate from one version to the next. The actual migration experience would need to be studied from changelogs and community reports.

---

## Summary

Laravel is a mature, well-designed framework that has solved many problems in web development. Its key contributions are:

1. **The service container** as a dependency injection system that makes applications testable and modular
2. **Service providers** as a two-phase initialization system that prevents circular dependencies
3. **The middleware pipeline** as a composable request/response processing chain
4. **Eloquent ORM** as an active record implementation with relationship support
5. **Blade templates** as a compilation-based templating engine with components
6. **Artisan CLI** as a code generation and task automation tool
7. **Convention over configuration** as a philosophy that reduces boilerplate

For a Pony web framework, the most transferable lessons are:
- **The container pattern** (type registry, not reflection engine)
- **Two-phase initialization** (register then boot)
- **Middleware as pipeline** (function composition, not stack)
- **Conventions that reduce configuration** (sensible defaults, explicit overrides)
- **Composable packages** (each package has a single reason to change)
- **Errors as data, not exceptions** (validation returns structured errors)
- **Testing tools for every feature** (the framework should make testing easy)

The Pony framework's existing architecture (packages, actor model, pure Pony) is well-suited to implementing these patterns. The key is to adapt Laravel's wisdom to Pony's constraints — no reflection, no magic methods, no dynamic typing — while preserving the developer experience that makes Laravel successful.