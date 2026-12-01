require "spec_helper"
require "fileutils"
require "open3"
require "shellwords"
require "tmpdir"

RSpec.describe "Setup dependency installation" do # rubocop:disable RSpec/DescribeClass -- Exercises the executable setup script.
  let(:project_root) { File.expand_path("../..", __dir__) }
  let(:root) { Dir.mktmpdir("setup-spec-") }

  after do
    FileUtils.remove_entry(root)
  end

  before do
    FileUtils.mkdir_p("#{root}/bin")
    FileUtils.mkdir_p("#{root}/shims")
    FileUtils.cp("#{project_root}/bin/setup", "#{root}/bin/setup")
    FileUtils.cp("#{project_root}/bin/yarn", "#{root}/bin/yarn")
    write_executable("gem", "exit 0")
    ruby = Shellwords.escape(RbConfig.ruby)
    bundler = Shellwords.escape(Gem.bin_path("bundler", "bundle"))
    # Only execute the real dotenv subprocess, never gem installation or cleanup.
    write_executable("bundle", "if [ \"$1\" = exec ]; then exec #{ruby} #{bundler} \"$@\"; fi\nexit 0")
    write_executable("yarn", 'printf "%s" "$FONTAWESOME_PACKAGE_TOKEN" > "$TOKEN_OUTPUT"')
    # Stop setup before migrations or database resets can run.
    write_executable("rails", 'printf "%s" "$FONTAWESOME_PACKAGE_TOKEN" > "$PARENT_TOKEN_OUTPUT"' + "\nexit 1", directory: "bin")
  end

  it "loads the local token before Yarn without exporting it into the calling shell" do
    File.write("#{root}/.env.development", "FONTAWESOME_PACKAGE_TOKEN=tracked-example\n")
    File.write("#{root}/.env.development.local", "FONTAWESOME_PACKAGE_TOKEN=local-example\n")

    expect(installed_token).to eq("local-example")
  end

  it "preserves an exported token over dotenv values" do
    File.write("#{root}/.env.development.local", "FONTAWESOME_PACKAGE_TOKEN=local-example\n")

    expect(installed_token("exported-example")).to eq("exported-example")
  end

  it "allows missing optional dotenv files" do
    File.write("#{root}/.env.development", "FONTAWESOME_PACKAGE_TOKEN=development-example\n")

    expect(installed_token).to eq("development-example")
  end

  it "loads the token for both bin/dev asset watchers" do
    File.write("#{root}/.env.development.local", "FONTAWESOME_PACKAGE_TOKEN=watcher-example\n")
    commands = File.readlines("#{project_root}/Procfile.dev").grep(/\A(?:js|css):/)

    expect(commands.size).to eq(2)
    commands.each do |line|
      command = line.split(":", 2).last.strip
      expect(installed_token(command: ["sh", "-c", command])).to eq("watcher-example")
    end
  end

  it "uses test dotenv files without loading development or generic local values" do
    File.write("#{root}/.env.development.local", "FONTAWESOME_PACKAGE_TOKEN=development-example\n")
    File.write("#{root}/.env.local", "FONTAWESOME_PACKAGE_TOKEN=generic-local-example\n")
    File.write("#{root}/.env.test", "FONTAWESOME_PACKAGE_TOKEN=test-example\n")
    command = ["bin/yarn", "--version"]

    expect(installed_token(command: command, rails_environment: "test")).to eq("test-example")

    File.write("#{root}/.env.test.local", "FONTAWESOME_PACKAGE_TOKEN=test-local-example\n")
    expect(installed_token(command: command, rails_environment: "test")).to eq("test-local-example")
  end

  def write_executable(name, body, directory: "shims")
    path = "#{root}/#{directory}/#{name}"
    File.write(path, "#!/bin/sh\n#{body}\n")
    FileUtils.chmod(0o755, path)
  end

  def installed_token(exported_token = nil, command: nil, rails_environment: "development")
    environment = {
      "PATH" => "#{root}/shims:#{ENV.fetch("PATH")}",
      "BUNDLE_GEMFILE" => "#{project_root}/Gemfile",
      "RAILS_ENV" => rails_environment,
      "FONTAWESOME_PACKAGE_TOKEN" => exported_token,
      "TOKEN_OUTPUT" => "#{root}/installed-token",
      "PARENT_TOKEN_OUTPUT" => "#{root}/parent-token"
    }
    output, = Open3.capture2e(environment, *(command || [RbConfig.ruby, "#{root}/bin/setup"]), chdir: root)
    expect(File).to exist("#{root}/installed-token"), output
    expect(File.read("#{root}/parent-token")).to eq(exported_token.to_s) unless command
    File.read("#{root}/installed-token")
  end
end
