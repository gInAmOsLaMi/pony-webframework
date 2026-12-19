// Demo program showing the template engine in action.

use "collections"

actor Main
  new create(env: Env) =>
    // ===== Template (plain text, no escaping) =====
    env.out.print("=== Template (no escaping) ===")

    let template1 =
      try
        Template.parse("Hello {{ name }}! You have {{ count }} messages.")?
      else
        env.err.print("Parse failed")
        return
      end

    let values1 = TemplateValues
    values1("name") = "Alice"
    values1("count") = "5"

    try
      env.out.print(template1.render(values1)?)
    end

    // ===== Loop =====
    env.out.print("\n=== Loop ===")

    let template2 =
      try
        Template.parse("Items: {{ for item in items }}{{ item }} {{ end }}")?
      else
        env.err.print("Parse failed")
        return
      end

    let values2 = TemplateValues
    let items_array = Array[TemplateValue]
    items_array.push(TemplateValue.create_simple("apple"))
    items_array.push(TemplateValue.create_simple("banana"))
    items_array.push(TemplateValue.create_simple("cherry"))
    values2("items") = TemplateValue.create_simple(consume items_array)

    try
      env.out.print(template2.render(values2)?)
    end

    // ===== If/Else =====
    env.out.print("\n=== If/Else ===")

    let template3 =
      try
        Template.parse(
          "{{ if logged_in }}Welcome back, {{ user }}!{{ else }}Please log in.{{ end }}")?
      else
        env.err.print("Parse failed")
        return
      end

    let values3a = TemplateValues
    values3a("logged_in") = "yes"
    values3a("user") = "Bob"

    try
      env.out.print("Logged in: " + template3.render(values3a)?)
    end

    let values3b = TemplateValues
    try
      env.out.print("Not logged in: " + template3.render(values3b)?)
    end

    // ===== IfNot =====
    env.out.print("\n=== IfNot ===")

    let template4 =
      try
        Template.parse("{{ ifnot name }}Anonymous{{ else }}{{ name }}{{ end }}")?
      else
        env.err.print("Parse failed")
        return
      end

    try
      env.out.print("No name: " + template4.render(TemplateValues)?)
    end

    let values4 = TemplateValues
    values4("name") = "Charlie"
    try
      env.out.print("With name: " + template4.render(values4)?)
    end

    // ===== Filters =====
    env.out.print("\n=== Filters ===")

    let template5 =
      try
        Template.parse("{{ name | upper }} | {{ name | lower }} | {{ name | title }}")?
      else
        env.err.print("Parse failed")
        return
      end

    let values5 = TemplateValues
    values5("name") = "hello world"
    try
      env.out.print(template5.render(values5)?)
    end

    // ===== Filter with args =====
    env.out.print("\n=== Filter with args ===")

    let template6 =
      try
        Template.parse("{{ name | default(\"Guest\") }} | {{ text | replace(\"foo\", \"bar\") }}")?
      else
        env.err.print("Parse failed")
        return
      end

    let values6 = TemplateValues
    values6("name") = ""
    values6("text") = "foo foo foo"
    try
      env.out.print(template6.render(values6)?)
    end

    // ===== Pipe chain =====
    env.out.print("\n=== Pipe chain ===")

    let template7 =
      try
        Template.parse("{{ name | trim | upper | default(\"ANON\") }}")?
      else
        env.err.print("Parse failed")
        return
      end

    let values7a = TemplateValues
    values7a("name") = "  alice  "
    try
      env.out.print("With value: " + template7.render(values7a)?)
    end

    let values7b = TemplateValues
    try
      env.out.print("Without value: " + template7.render(values7b)?)
    end

    // ===== String literal pipe source =====
    env.out.print("\n=== String literal pipe source ===")

    let template8 =
      try
        Template.parse("{{ \"hello world\" | upper }}")?
      else
        env.err.print("Parse failed")
        return
      end

    try
      env.out.print(template8.render(TemplateValues)?)
    end

    // ===== Nested property =====
    env.out.print("\n=== Nested property ===")

    let template9 =
      try
        Template.parse("User: {{ user.name }}, Email: {{ user.email }}")?
      else
        env.err.print("Parse failed")
        return
      end

    let user_props = Map[String, TemplateValue]
    user_props("name") = TemplateValue.create_simple("Diana")
    user_props("email") = TemplateValue.create_simple("diana@example.com")

    let values9 = TemplateValues
    values9("user") = TemplateValue.create("", user_props)

    try
      env.out.print(template9.render(values9)?)
    end

    // ===== Include =====
    env.out.print("\n=== Include ===")

    let ctx = TemplateContext(where partials' =
      recover val
        let p = Map[String, String]
        p("greeting") = "Hello {{ name }} from partial!"
        p
      end
    )

    let template10 =
      try
        Template.parse("Before include. {{ include \"greeting\" }} After include.", ctx)?
      else
        env.err.print("Parse failed")
        return
      end

    let values10 = TemplateValues
    values10("name") = "Eve"
    try
      env.out.print(template10.render(values10)?)
    end

    // ===== Template Inheritance =====
    env.out.print("\n=== Template Inheritance ===")

    let ctx2 = TemplateContext(where partials' =
      recover val
        let p = Map[String, String]
        p("base") =
          "<html>\n" +
          "<head>{{ block head }}<title>Default</title>{{ end }}</head>\n" +
          "<body>{{ block content }}(empty){{ end }}</body>\n" +
          "</html>"
        p
      end
    )

    let child_template =
      try
        Template.parse(
          "{{ extends \"base\" }}" +
          "{{ block head }}<title>{{ page_title }}</title>{{ end }}" +
          "{{ block content }}<h1>{{ page_title }}</h1><p>{{ body }}</p>{{ end }}",
          ctx2)?
      else
        env.err.print("Parse failed")
        return
      end

    let values11 = TemplateValues
    values11("page_title") = "My Page"
    values11("body") = "Welcome to my page!"

    try
      env.out.print(child_template.render(values11)?)
    end

    // ===== HTMLTemplate with auto-escaping =====
    env.out.print("\n=== HTMLTemplate (auto-escaping) ===")

    let html_template =
      try
        HTMLTemplate.parse(
          "<h1>{{ title }}</h1>\n" +
          "<p>{{ message }}</p>\n" +
          "<a href=\"{{ url }}\">{{ link_text }}</a>")?
      else
        env.err.print("Parse failed")
        return
      end

    let html_values = TemplateValues
    html_values("title") = "Hello & welcome"
    html_values("message") = "<script>alert('xss')</script>"
    html_values("url") = "https://example.com/?q=a&b=c"
    html_values("link_text") = "Click <here>"

    try
      env.out.print(html_template.render(html_values)?)
    end

    // ===== HTMLTemplate with unescaped =====
    env.out.print("\n=== HTMLTemplate (unescaped) ===")

    let html_values2 = TemplateValues
    html_values2("title") = "Page Title"
    html_values2.unescaped("message", "<em>This is <b>safe</b> HTML</em>")
    html_values2("url") = "https://example.com"
    html_values2("link_text") = "Home"

    try
      env.out.print(html_template.render(html_values2)?)
    end

    // ===== render_split demo =====
    env.out.print("\n=== render_split ===")

    let split_template =
      try
        Template.parse("Prefix {{ a }} Middle {{ b }} Suffix")?
      else
        env.err.print("Parse failed")
        return
      end

    let split_values = TemplateValues
    split_values("a") = "A"
    split_values("b") = "B"

    try
      let result = split_template.render_split(split_values)?
      let statics = result._1
      let dynamics = result._2
      var statics_str = ""
      for s in statics.values() do
        statics_str = statics_str + s + " | "
      end
      var dynamics_str = ""
      for d in dynamics.values() do
        dynamics_str = dynamics_str + d + " | "
      end
      env.out.print("Statics: " + statics_str)
      env.out.print("Dynamics: " + dynamics_str)
      // Verify roundtrip
      var reconstructed = ""
      try
        var i: USize = 0
        while i < dynamics.size() do
          reconstructed = reconstructed + statics(i)? + dynamics(i)?
          i = i + 1
        end
        reconstructed = reconstructed + statics(i)?
      end
      env.out.print("Reconstructed: " + reconstructed)
    end

    // ===== render_to demo =====
    env.out.print("\n=== render_to (custom sink) ===")

    let custom_sink = recover ref CustomSink end
    let to_template =
      try
        Template.parse("Start {{ x }} End")?
      else
        env.err.print("Parse failed")
        return
      end

    let to_values = TemplateValues
    to_values("x") = "MIDDLE"
    try
      to_template.render_to(custom_sink, to_values)?
      env.out.print("Sink received: " + custom_sink.result())
    end

    env.out.print("\n=== All demos completed ===")


class ref CustomSink is TemplateSink
  var _parts: Array[String] = []

  fun ref literal(text: String) =>
    _parts.push("LITERAL:" + text)

  fun ref dynamic_value(value: String) =>
    _parts.push("DYNAMIC:" + value)

  fun result(): String =>
    var output = ""
    for p in _parts.values() do
      output = output + p + " | "
    end
    output