defmodule Pyro.Studio.MCP.Catalog do
  @moduledoc """
  The tools and prompts of the Studio MCP server (`Pyro.Studio.MCP.Server`).

  A tool is a name, a description, a JSON Schema for its arguments and the
  `Pyro.Studio.MCP.Tools` function that runs it with the arguments as an
  atom-keyed map. A prompt is a name, a description, its arguments and the
  `Tools` function that writes its text.
  """

  @tools [
    %{
      name: "a11y_audit",
      description:
        "Runs axe-core on one story cell and returns its violations and the checks that need review:\nrule id, impact, help, helpUrl and the failing nodes. With all: true it audits every cell of\na component (or of the library) and returns a summary by rule; it lists the cells that it skipped.\nNeeds an open Studio page, but no screen capture permission.",
      fun: :a11y_audit,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "all" => %{
            "description" =>
              "Audit every story cell of the component, or of the library without a component",
            "type" => "boolean"
          },
          "cell" => %{
            "description" => "Cell id (default: first cell; ignored with all)",
            "type" => "string"
          },
          "component" => %{
            "description" => "Component name, tag or module (required unless all is true)",
            "type" => "string"
          },
          "limit" => %{
            "description" => "With all: the most cells to audit (default 40, at most 200)",
            "type" => "integer"
          },
          "part" => %{
            "description" =>
              "Apply the state to this named part instead of the host and its first part",
            "type" => "string"
          },
          "state" => %{
            "description" => "rest, hover, focus_visible or active (default: the cell's state)",
            "type" => "string"
          },
          "story" => %{
            "description" => "Story name (default: first story; with all: every story)",
            "type" => "string"
          },
          "theme" => %{"description" => "Override the cell's theme", "type" => "string"},
          "modes" => %{
            "description" =>
              "Force design modes, such as {\"density\": \"compact\"}; see `modes` in list_components",
            "type" => "object",
            "additionalProperties" => %{"type" => "string"}
          },
          "width" => %{
            "description" => "Preview viewport width in CSS pixels (default 800)",
            "type" => "integer"
          }
        },
        "type" => "object"
      }
    },
    %{
      name: "accept_baseline",
      description:
        "Captures a story cell and stores it as the accepted baseline under the library's test/snapshots.",
      fun: :accept_baseline,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "cell" => %{"description" => "Cell id (default: first cell)", "type" => "string"},
          "component" => %{"description" => "Component name, tag or module", "type" => "string"},
          "crop" => %{
            "description" => "Crop to the host (default) or to the named part, padded by 16px",
            "enum" => ["host", "part"]
          },
          "forced_colors" => %{
            "description" => "Not supported by native capture; returns a note",
            "type" => "boolean"
          },
          "part" => %{
            "description" =>
              "Apply the state to this named part instead of the host and its first part",
            "type" => "string"
          },
          "reduced_motion" => %{
            "description" => "Not supported by native capture; returns a note",
            "type" => "boolean"
          },
          "scale" => %{
            "description" => "1x (default) downscales to CSS pixels; native keeps device pixels",
            "enum" => ["1x", "native"]
          },
          "state" => %{
            "description" => "rest, hover, focus_visible or active (default: the cell's state)",
            "type" => "string"
          },
          "story" => %{"description" => "Story name (default: first story)", "type" => "string"},
          "theme" => %{"description" => "Override the cell's theme", "type" => "string"},
          "modes" => %{
            "description" =>
              "Force design modes, such as {\"density\": \"compact\"}; see `modes` in list_components",
            "type" => "object",
            "additionalProperties" => %{"type" => "string"}
          },
          "width" => %{
            "description" => "Preview viewport width in CSS pixels (default 800)",
            "type" => "integer"
          }
        },
        "required" => ["component"],
        "type" => "object"
      }
    },
    %{
      name: "compare",
      description:
        "Captures a story cell and compares it with the accepted baseline. Returns a diff PNG and the changed-pixel percentage.",
      fun: :compare,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "cell" => %{"description" => "Cell id (default: first cell)", "type" => "string"},
          "component" => %{"description" => "Component name, tag or module", "type" => "string"},
          "crop" => %{
            "description" => "Crop to the host (default) or to the named part, padded by 16px",
            "enum" => ["host", "part"]
          },
          "forced_colors" => %{
            "description" => "Not supported by native capture; returns a note",
            "type" => "boolean"
          },
          "part" => %{
            "description" =>
              "Apply the state to this named part instead of the host and its first part",
            "type" => "string"
          },
          "reduced_motion" => %{
            "description" => "Not supported by native capture; returns a note",
            "type" => "boolean"
          },
          "scale" => %{
            "description" => "1x (default) downscales to CSS pixels; native keeps device pixels",
            "enum" => ["1x", "native"]
          },
          "state" => %{
            "description" => "rest, hover, focus_visible or active (default: the cell's state)",
            "type" => "string"
          },
          "story" => %{"description" => "Story name (default: first story)", "type" => "string"},
          "theme" => %{"description" => "Override the cell's theme", "type" => "string"},
          "modes" => %{
            "description" =>
              "Force design modes, such as {\"density\": \"compact\"}; see `modes` in list_components",
            "type" => "object",
            "additionalProperties" => %{"type" => "string"}
          },
          "tolerance" => %{
            "description" => "Ignore channel differences up to this value, 0 to 255 (default 0)",
            "type" => "integer"
          },
          "width" => %{
            "description" => "Preview viewport width in CSS pixels (default 800)",
            "type" => "integer"
          }
        },
        "required" => ["component"],
        "type" => "object"
      }
    },
    %{
      name: "contact_sheet",
      description:
        "Captures every cell of a story's matrix and returns one labelled grid image plus a JSON legend.",
      fun: :contact_sheet,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "columns" => %{
            "description" => "Grid columns (default: square-ish)",
            "type" => "integer"
          },
          "component" => %{"description" => "Component name, tag or module", "type" => "string"},
          "scale" => %{
            "description" => "1x (default) downscales to CSS pixels; native keeps device pixels",
            "enum" => ["1x", "native"]
          },
          "story" => %{"description" => "Story name (default: first story)", "type" => "string"},
          "width" => %{
            "description" => "Preview viewport width in CSS pixels (default 800)",
            "type" => "integer"
          }
        },
        "required" => ["component"],
        "type" => "object"
      }
    },
    %{
      name: "design_tokens",
      description:
        "Searches the design tokens (DTCG) by name or path substring and returns each token's value per theme.",
      fun: :design_tokens,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "limit" => %{
            "description" => "Maximum number of tokens (default 50)",
            "type" => "integer"
          },
          "query" => %{
            "description" =>
              "Substring of the token path (color.neutral.base) or CSS name (--color-neutral-base)",
            "type" => "string"
          },
          "theme" => %{"description" => "Only return values for this theme", "type" => "string"}
        },
        "type" => "object"
      }
    },
    %{
      name: "dismiss_annotation",
      description:
        "Dismisses a pending or acknowledged annotation that needs no change, with the reason.",
      fun: :dismiss_annotation,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "id" => %{"description" => "The annotation id", "type" => "string"},
          "reason" => %{"description" => "Why no change is needed", "type" => "string"}
        },
        "required" => ["id", "reason"],
        "type" => "object"
      }
    },
    %{
      name: "edit_component",
      description:
        "Applies a structured edit to the `component do ... end` block, keeping formatting and comments.\nOps: \"add_prop\" (name, type, opts) and \"set_component_option\" (key, value, or code for raw Elixir).\nReturns a unified diff; `then` defaults to [\"validate\"] and may add \"screenshot\".",
      fun: :edit_component,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "cell" => %{"description" => "Cell for the follow-up screenshot", "type" => "string"},
          "code" => %{
            "description" => "set_component_option: raw Elixir code instead of value",
            "type" => "string"
          },
          "component" => %{"description" => "Component name, tag or module", "type" => "string"},
          "key" => %{
            "description" => "set_component_option: option name such as description",
            "type" => "string"
          },
          "name" => %{"description" => "add_prop: prop name", "type" => "string"},
          "op" => %{"description" => "The edit", "enum" => ["add_prop", "set_component_option"]},
          "opts" => %{
            "description" =>
              "add_prop: options such as {\"default\": \"x\"}; strings starting with \":\" become atoms",
            "type" => "object"
          },
          "story" => %{"description" => "Story for the follow-up screenshot", "type" => "string"},
          "then" => %{
            "description" => "Follow-up steps: \"validate\", \"screenshot\"",
            "items" => %{"type" => "string"},
            "type" => "array"
          },
          "type" => %{
            "description" =>
              "add_prop: type such as \"string\", \"boolean\" or \"{:list, :string}\"",
            "type" => "string"
          },
          "value" => %{"description" => "set_component_option: JSON value"}
        },
        "required" => ["op", "component"],
        "type" => "object"
      }
    },
    %{
      name: "get_annotation",
      description:
        "Returns one Studio annotation: the developer's comment, the story context\n(component, source file, story, cell, theme, modes, state, width), the selection, the\nelements below it (composed paths through shadow roots, host props, parts and\ncomputed styles), nearby text, Claude's thread, and the image of the selection.",
      fun: :get_annotation,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "id" => %{"description" => "The annotation id, such as ann_x1y2z3", "type" => "string"}
        },
        "required" => ["id"],
        "type" => "object"
      }
    },
    %{
      name: "get_component",
      description:
        "Returns a component's DSL source and an IR summary: props, events, slots, parts,\ncssParts, cssProperties, stories and current diagnostics.",
      fun: :get_component,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "component" => %{"description" => "Component name, tag or module", "type" => "string"}
        },
        "required" => ["component"],
        "type" => "object"
      }
    },
    %{
      name: "list_annotations",
      description:
        "Lists Studio annotations, newest first, optionally for one component and status.",
      fun: :list_annotations,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "component" => %{"description" => "Component name, tag or module", "type" => "string"},
          "status" => %{
            "description" => "Only annotations with this status",
            "enum" => ["pending", "acknowledged", "resolved", "dismissed"]
          }
        },
        "type" => "object"
      }
    },
    %{
      name: "list_directives",
      description:
        "Lists the directives that a ~PYRO template can write: Pyro's own (:if, :for, :part...) and those of the\ntemplate extensions of the app, as written with their prefix (:pm-read), with their handlers (pm_run(...))\nand functions (pm_text(...)). Each has its doc, where it goes, its extension, and the module that documents it.\nUse it to complete or check a directive's name.",
      fun: :list_directives,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "prefix" => %{
            "description" => "Only the names that start with this text (\":pm-r\", \"pm_\")",
            "type" => "string"
          }
        },
        "type" => "object"
      }
    },
    %{
      name: "list_components",
      description:
        "Lists every Pyro component with its tag, module, source file, compile status and story names.",
      fun: :list_components,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{},
        "type" => "object"
      }
    },
    %{
      name: "resolve_annotation",
      description:
        "Marks a pending or acknowledged annotation as resolved, with a short summary of the change.",
      fun: :resolve_annotation,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "id" => %{"description" => "The annotation id", "type" => "string"},
          "summary" => %{
            "description" => "What you changed, in plain sentences",
            "type" => "string"
          }
        },
        "required" => ["id", "summary"],
        "type" => "object"
      }
    },
    %{
      name: "run_tests",
      description:
        "Runs the generated tests of one component: its LiveViewTest file, in\nthe test app (the Brewery demo). It takes a while: the app\ncompiles first. For the browser specs, use spec_results.",
      fun: :run_tests,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "component" => %{"description" => "Component name, tag or module", "type" => "string"}
        },
        "required" => ["component"],
        "type" => "object"
      }
    },
    %{
      name: "scaffold_component",
      description:
        "Creates a component with `mix pyro.gen.component` and adds it to the library: a blank\ntemplate that compiles and passes every check, or a renamed copy of an existing component.\nThen runs the generator and returns the new file and the diagnostics. Edit the file next.",
      fun: :scaffold_component,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "description" => %{"description" => "One-line summary", "type" => "string"},
          "from" => %{
            "description" => "Copy this existing component module instead of the blank template",
            "type" => "string"
          },
          "guide" => %{"description" => "When to use the component", "type" => "string"},
          "module" => %{
            "description" => "The new module, such as Pyro.Components.Card",
            "type" => "string"
          },
          "name" => %{
            "description" => "snake_case component name (default: from the module)",
            "type" => "string"
          }
        },
        "required" => ["module"],
        "type" => "object"
      }
    },
    %{
      name: "screenshot",
      description:
        "Captures one story cell (theme, state, viewport width, optional part) as a PNG cropped to the\ncomponent. The Studio page in the developer's browser takes the picture, so Studio must be\nopen with capture enabled. Images are expensive: prefer `snapshot` for structure and CSS values.",
      fun: :screenshot,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "cell" => %{"description" => "Cell id (default: first cell)", "type" => "string"},
          "component" => %{"description" => "Component name, tag or module", "type" => "string"},
          "crop" => %{
            "description" => "Crop to the host (default) or to the named part, padded by 16px",
            "enum" => ["host", "part"]
          },
          "forced_colors" => %{
            "description" => "Not supported by native capture; returns a note",
            "type" => "boolean"
          },
          "part" => %{
            "description" =>
              "Apply the state to this named part instead of the host and its first part",
            "type" => "string"
          },
          "reduced_motion" => %{
            "description" => "Not supported by native capture; returns a note",
            "type" => "boolean"
          },
          "scale" => %{
            "description" => "1x (default) downscales to CSS pixels; native keeps device pixels",
            "enum" => ["1x", "native"]
          },
          "state" => %{
            "description" => "rest, hover, focus_visible or active (default: the cell's state)",
            "type" => "string"
          },
          "story" => %{"description" => "Story name (default: first story)", "type" => "string"},
          "theme" => %{"description" => "Override the cell's theme", "type" => "string"},
          "modes" => %{
            "description" =>
              "Force design modes, such as {\"density\": \"compact\"}; see `modes` in list_components",
            "type" => "object",
            "additionalProperties" => %{"type" => "string"}
          },
          "width" => %{
            "description" => "Preview viewport width in CSS pixels (default 800)",
            "type" => "integer"
          }
        },
        "required" => ["component"],
        "type" => "object"
      }
    },
    %{
      name: "snapshot",
      description:
        "Returns the serialized shadow DOM and the computed styles of named parts of one story cell.\nMuch cheaper than a screenshot when you only need structure or a CSS value.\nNeeds an open Studio page, but no screen capture permission.",
      fun: :snapshot,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "cell" => %{"description" => "Cell id (default: first cell)", "type" => "string"},
          "component" => %{"description" => "Component name, tag or module", "type" => "string"},
          "crop" => %{
            "description" => "Crop to the host (default) or to the named part, padded by 16px",
            "enum" => ["host", "part"]
          },
          "forced_colors" => %{
            "description" => "Not supported by native capture; returns a note",
            "type" => "boolean"
          },
          "part" => %{
            "description" =>
              "Apply the state to this named part instead of the host and its first part",
            "type" => "string"
          },
          "parts" => %{
            "description" => "Only these parts (default: all)",
            "items" => %{"type" => "string"},
            "type" => "array"
          },
          "properties" => %{
            "description" => "CSS properties to read (default: a common set)",
            "items" => %{"type" => "string"},
            "type" => "array"
          },
          "reduced_motion" => %{
            "description" => "Not supported by native capture; returns a note",
            "type" => "boolean"
          },
          "scale" => %{
            "description" => "1x (default) downscales to CSS pixels; native keeps device pixels",
            "enum" => ["1x", "native"]
          },
          "state" => %{
            "description" => "rest, hover, focus_visible or active (default: the cell's state)",
            "type" => "string"
          },
          "story" => %{"description" => "Story name (default: first story)", "type" => "string"},
          "theme" => %{"description" => "Override the cell's theme", "type" => "string"},
          "modes" => %{
            "description" =>
              "Force design modes, such as {\"density\": \"compact\"}; see `modes` in list_components",
            "type" => "object",
            "additionalProperties" => %{"type" => "string"}
          },
          "width" => %{
            "description" => "Preview viewport width in CSS pixels (default 800)",
            "type" => "integer"
          }
        },
        "required" => ["component"],
        "type" => "object"
      }
    },
    %{
      name: "spec_results",
      description:
        "Returns the last run of the browser specs: the interaction specs of the\noverlay and drag components, which open story previews in headless\nChromium, for each target (only `elements` today). `mix test` in\npyro_studio runs them and writes the results that this tool reads.",
      fun: :spec_results,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "failures_only" => %{
            "description" => "Only the failed specs (default false)",
            "type" => "boolean"
          }
        },
        "type" => "object"
      }
    },
    %{
      name: "validate",
      description:
        "Runs `mix pyro.gen` in the library process and returns diagnostics with file:line, why and fix.",
      fun: :validate,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{},
        "type" => "object"
      }
    },
    %{
      name: "write_component",
      description:
        "Replaces a component's whole source file when a structured edit cannot express the change.\nOnly files under the library's lib directory can be written. Returns a unified diff and the\ndiagnostics of a validate run; add \"screenshot\" to `then` for a picture.",
      fun: :write_component,
      input_schema: %{
        "$schema" => "https://json-schema.org/draft/2020-12/schema",
        "properties" => %{
          "cell" => %{"description" => "Cell for the follow-up screenshot", "type" => "string"},
          "component" => %{
            "description" => "Component name, tag or module (its source file is replaced)",
            "type" => "string"
          },
          "path" => %{
            "description" => "Or a path relative to the library root, under lib/",
            "type" => "string"
          },
          "source" => %{"description" => "The complete new file contents", "type" => "string"},
          "story" => %{"description" => "Story for the follow-up screenshot", "type" => "string"},
          "then" => %{
            "description" => "Follow-up steps: \"validate\", \"screenshot\"",
            "items" => %{"type" => "string"},
            "type" => "array"
          }
        },
        "required" => ["source"],
        "type" => "object"
      }
    }
  ]

  @prompts [
    %{
      name: "review_component",
      description:
        "Review a component: look at its contact sheet, compare against baselines and report problems before editing.",
      title: "Review a Pyro component",
      fun: :review_prompt,
      arguments: [
        %{
          "description" => "Component name, tag or module",
          "name" => "component",
          "required" => true
        },
        %{
          "description" => "Story to review (default: first story)",
          "name" => "story",
          "required" => false
        }
      ]
    },
    %{
      name: "ste_review",
      description:
        "Review the documentation of a component for Simplified Technical English, and propose rewrites.",
      title: "Review a component for Simplified Technical English",
      fun: :ste_review_prompt,
      arguments: [
        %{
          "description" => "Component name, tag or module",
          "name" => "component",
          "required" => true
        }
      ]
    }
  ]

  @doc "Every tool, in the order the server lists them."
  def tools, do: @tools

  @doc "The tool with this name, or nil."
  def tool(name), do: Enum.find(@tools, &(&1.name == name))

  @doc "Every prompt."
  def prompts, do: @prompts

  @doc "The prompt with this name, or nil."
  def prompt(name), do: Enum.find(@prompts, &(&1.name == name))
end
