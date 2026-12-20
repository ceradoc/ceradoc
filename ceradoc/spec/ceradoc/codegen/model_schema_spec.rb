# frozen_string_literal: true

require 'spec_helper'
require 'open3'

RSpec.describe 'Shared runtime-neutral model schema' do
  root = File.expand_path('../../../..', __dir__)

  it 'matches the committed schema and generated Rust/TS models' do
    [
      ['ceradoc/ext/ceradoc_rs/codegen/extract_model_schema.rb', '--check'],
      ['ceradoc/ext/ceradoc_rs/codegen/generate_models.rb', '--check']
    ].each do |script, flag|
      env = { 'BUNDLE_GEMFILE' => File.join(root, 'Gemfile') }
      out, status = Open3.capture2e(env, RbConfig.ruby, '-rbundler/setup',
                                    File.join(root, script), flag, chdir: root)
      expect(status.success?).to be(true), out
    end
  end
end
