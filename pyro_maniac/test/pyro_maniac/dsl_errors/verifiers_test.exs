Code.put_compiler_option(:debug_info, true)

defmodule PyroManiac.DslErrors.VerifiersTest do
  @moduledoc """
  Spark verifiers run in the `@after_verify` hook and have their errors
  downgraded to compile-time warnings on stderr (deps/spark/lib/spark/dsl.ex:539),
  so `assert_raise` does not catch them. Capture stderr instead via the
  `assert_dsl_warning/2` helper.
  """
  use ExUnit.Case, async: false

  import PyroManiac.Test.DslError

  describe "ValidateDefaultLabel" do
    test "default_label references unknown field (with did-you-mean)" do
      expected = """
      [PyroManiac.DslErrors.VerifiersTest.BadDefaultLabel]
      pyro_maniac -> default_label defined in <FILE:LINE>:
        default_label :nme does not exist as an attribute, calculation, or aggregate on this resource

        Did you mean:
          * :name
      │
      <LINE> │             default_label(:nme)
      │             ~~~~~~~~~~~~~~~~~~~
      │
      └─ <FILE:LINE>: (file)\
      """

      assert_dsl_warning expected do
        defmodule BadDefaultLabel do
          use Ash.Resource,
            domain: nil,
            data_layer: :embedded,
            extensions: [PyroManiac.Resource]

          pyro_maniac do
            default_label(:nme)
          end

          attributes do
            attribute :name, :string, public?: true
          end

          actions do
            defaults [:read]
          end
        end
      end
    end
  end

  describe "VerifyExportFiles" do
    test "export_files names a resource with PyroManiac.Exports" do
      expected = """
      [PyroManiac.DslErrors.VerifiersTest.BadExportFiles]
      pyro_maniac -> export_files defined in <FILE:LINE>:
        export_files PyroManiac.DslErrors.VerifiersTest.NotExports is not a resource with `PyroManiac.Exports`: add the extension to it, or name the export file resource
      │
      <LINE> │             export_files PyroManiac.DslErrors.VerifiersTest.NotExports
      │             ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      │
      └─ <FILE:LINE>: (file)\
      """

      assert_dsl_warning expected do
        defmodule NotExports do
          use Ash.Resource, domain: nil, data_layer: :embedded

          attributes do
            attribute :name, :string, public?: true
          end
        end

        defmodule BadExportFiles do
          use Ash.Resource,
            domain: nil,
            data_layer: :embedded,
            extensions: [PyroManiac.Resource]

          pyro_maniac do
            default_label(:name)
            export_files PyroManiac.DslErrors.VerifiersTest.NotExports
            expose :read, export?: true
          end

          attributes do
            attribute :name, :string, public?: true
          end

          actions do
            defaults [:read]
          end
        end
      end
    end

    test "export_files needs a read exposed with export? true" do
      expected = """
      [PyroManiac.DslErrors.VerifiersTest.NoExportRead]
      pyro_maniac -> export_files defined in <FILE:LINE>:
        export_files names where full exports are stored, but no read is exposed with `export? true`: add it to the `expose` of a read, or remove `export_files`
      │
      <LINE> │             export_files PyroManiac.Nope
      │             ~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      │
      └─ <FILE:LINE>: (file)\
      """

      assert_dsl_warning expected do
        defmodule NoExportRead do
          use Ash.Resource,
            domain: nil,
            data_layer: :embedded,
            extensions: [PyroManiac.Resource]

          pyro_maniac do
            default_label(:name)
            export_files PyroManiac.Nope
            expose :read
          end

          attributes do
            attribute :name, :string, public?: true
          end

          actions do
            defaults [:read]
          end
        end
      end
    end
  end
end
