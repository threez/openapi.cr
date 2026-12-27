require "../../src/openapi"

source = "spec/fixtures/regressions.yaml"
doc = OpenAPI::Model::Document.from_file(source)

{
  "types"   => OpenAPI::Generator::TypesGenerator.new(OpenAPI::Generator::Types::DefaultHooks.new),
  "clients" => OpenAPI::Generator::ClientGenerator.new,
  "servers" => OpenAPI::Generator::MuxServerGenerator.new,
  "kemal"   => OpenAPI::Generator::KemalServerGenerator.new,
}.each do |name, gen|
  Dir.mkdir_p("spec/tmp/#{name}")
  path = "spec/tmp/#{name}/regressions.cr"
  ctx = OpenAPI::Generator::RenderContext.new(
    namespace: "Regressions",
    output_path: path,
    formats: Set{"json"},
    source_file: source,
    validate_params: true,
  )
  File.write(path, gen.generate(doc, ctx).first.content)
end
