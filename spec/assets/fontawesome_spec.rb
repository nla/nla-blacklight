require "spec_helper"
require "open3"

ENV["RAILS_ENV"] ||= "test"
require_relative "../../config/environment"

RSpec.describe "Locally hosted Font Awesome assets" do # rubocop:disable RSpec/DescribeClass -- Tests the asset integration, not one class.
  let(:assets) { Rails.application.assets }
  let(:stylesheet) { assets.find_asset("application.css").source }

  before do
    # Compile afresh so a stale build cannot hide a missing kit import.
    output, status = Open3.capture2e("yarn", "build:css", chdir: Rails.root)
    raise "Font Awesome CSS build failed:\n#{output}" unless status.success?
  end

  it "preserves all four styles, including variables used by CSS pseudo-elements" do
    %w[brands light regular solid].each do |style|
      expect(stylesheet).to include("--fa-font-#{style}:")
    end
    expect(stylesheet).to include(".fa-circle-info", ".fa-copy", ".fa-facebook")
  end

  it "fingerprints and publishes every font referenced by the kit" do
    published_assets = assets.find_all_linked_assets("manifest.js").map(&:logical_path)

    formats = %w[woff2 ttf]
    %w[brands-400 light-300 regular-400 solid-900].each do |style|
      formats.each do |format|
        name = "fa-#{style}.#{format}"
        font = assets.find_asset(name)

        expect(font).not_to be_nil, "Missing kit font: #{name}"
        expect(stylesheet).to include("#{Rails.application.config.assets.prefix}/#{font.digest_path}")
        expect(published_assets).to include(name)
      end
    end
  end

  it "does not load the remotely hosted kit" do
    layout = Rails.root.join("app/views/layouts/blacklight/base.html.erb").read

    expect(layout).not_to include("kit.fontawesome.com")
    remote_urls = stylesheet.scan(%r{(?:url\(|@import\s+)["']?(https?://[^\s"')]+)}).flatten
    expect(remote_urls.grep(/fontawesome\.com/)).to be_empty
  end
end
