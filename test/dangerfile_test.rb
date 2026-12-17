# Runs the Dangerfile's helpers against a real git repository, with Danger's DSL stubbed.
# Usage: ruby test/dangerfile_test.rb
require "minitest/autorun"
require "shellwords"
require "tmpdir"

FULL_DANGERFILE = File.read(File.expand_path("../Dangerfile", __dir__))
DANGERFILE = FULL_DANGERFILE.split("#### ENTRY POINT").first

class DangerHarness
  Diff = Struct.new(:patch)
  Git = Struct.new(:modified_files, :added_files, :patches) do
    def diff_for_file(file)
      patches[file] && Diff.new(patches[file])
    end
  end
  GitHub = Struct.new(:pr_labels)

  attr_reader :git, :github, :failures, :warnings

  def initialize(added:, modified: [], patches: {}, labels: [], source: DANGERFILE)
    @git = Git.new(modified, added, patches)
    @github = GitHub.new(labels)
    @failures = []
    @warnings = []
    instance_eval(source)
  end

  def fail(text) = @failures << text
  def warn(text) = @warnings << text
  def message(_text) = nil
  def markdown(_text) = nil
end

class DangerfileTest < Minitest::Test
  def setup
    @repo = Dir.mktmpdir
    git "init -q -b main"
    git "config user.email test@example.com"
    git "config user.name test"
    Dir.mkdir(File.join(@repo, "sdk"))
    File.write(File.join(@repo, "sdk", "README.md"), "x")
    git "add -A"
    git "commit -qm base"
  end

  def teardown
    FileUtils.rm_rf(@repo)
  end

  def git(command)
    system("git -C #{Shellwords.escape(@repo)} #{command}", exception: true)
  end

  def write(path, content)
    full = File.join(@repo, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, content)
  end

  def danger_in(dir, **kwargs)
    Dir.chdir(File.join(@repo, dir)) { DangerHarness.new(**kwargs).tap { |danger| yield danger } }
  end

  def test_pr_wide_rules_run_from_the_repository_root
    write("sdk/big.bin", "x" * 300_000)
    danger_in(".", added: ["sdk/big.bin"], labels: ["feat:PaywallV2"], source: FULL_DANGERFILE) do |danger|
      assert_equal 3, danger.failures.size
      assert_match(/change type labels/, danger.failures[0])
      assert_match(/missing required label/, danger.failures[1])
      assert_match(/increases the size of the repo/, danger.failures[2])
    end
  end

  def test_pr_wide_rules_are_skipped_from_an_sdk_folder
    write("sdk/big.bin", "x" * 300_000)
    danger_in("sdk", added: ["sdk/big.bin"], labels: ["feat:PaywallV2"], source: FULL_DANGERFILE) do |danger|
      assert_empty danger.failures
    end
  end

  def test_path_based_rules_still_run_from_an_sdk_folder
    file = "sdk/fastlane/Fastfile"
    patches = { file => "+  github_api(path: 'x')\n" }
    danger_in("sdk", added: [file], patches: patches, labels: ["pr:other"], source: FULL_DANGERFILE) do |danger|
      assert_equal 1, danger.failures.size
      assert_match(/direct `github_api` calls/, danger.failures.first)
    end
  end

  def test_size_check_fails_a_big_file_from_the_repository_root
    write("big.bin", "x" * 300_000)
    danger_in(".", added: ["big.bin"]) do |danger|
      danger.check_pr_size_increase
      assert_equal 1, danger.failures.size
    end
  end

  def test_size_check_fails_a_big_file_from_an_sdk_folder
    write("sdk/big.bin", "x" * 300_000)
    danger_in("sdk", added: ["sdk/big.bin"]) do |danger|
      danger.check_pr_size_increase
      assert_equal 1, danger.failures.size
    end
  end

  def test_generated_guard_fails_an_edit_from_the_repository_root
    danger_in(".", added: [], modified: ["lib/generated/codes.dart"]) do |danger|
      danger.fail_on_generated_edits(["lib/generated/"])
      assert_equal 1, danger.failures.size
    end
  end

  def test_generated_guard_fails_an_edit_from_an_sdk_folder
    danger_in("sdk", added: [], modified: ["sdk/lib/generated/codes.dart"]) do |danger|
      danger.fail_on_generated_edits(["lib/generated/"])
      assert_equal 1, danger.failures.size
    end
  end

  def test_generated_guard_ignores_another_folder_with_the_same_layout
    danger_in("sdk", added: [], modified: ["other/lib/generated/codes.dart"]) do |danger|
      danger.fail_on_generated_edits(["lib/generated/"])
      assert_empty danger.failures
    end
  end

  def test_generated_guard_respects_the_label
    danger_in("sdk", added: [], modified: ["sdk/lib/generated/codes.dart"], labels: ["pr:auto_codegen"]) do |danger|
      danger.fail_on_generated_edits(["lib/generated/"])
      assert_empty danger.failures
    end
  end

  def test_github_api_check_fails_a_fastlane_action_from_the_repository_root
    file = "fastlane/actions/x.rb"
    danger_in(".", added: [file], patches: { file => "+  github_api(path: 'x')\n" }) do |danger|
      danger.fail_on_direct_github_api_calls
      assert_equal 1, danger.failures.size
    end
  end

  def test_github_api_check_fails_a_fastlane_action_from_an_sdk_folder
    file = "sdk/fastlane/actions/x.rb"
    danger_in("sdk", added: [file], patches: { file => "+  github_api(path: 'x')\n" }) do |danger|
      danger.fail_on_direct_github_api_calls
      assert_equal 1, danger.failures.size
    end
  end

  def lockfile(checksums: ["rake (13.3.0)", "nokogiri (1.19.7-arm64-darwin)"], bundler: "2.6.6")
    lines = checksums&.map { |spec| "  #{spec} sha256=#{'a' * 64}\n" }&.join
    checksums_section = checksums ? "CHECKSUMS\n  my_plugin (0.5.0)\n#{lines}\n" : ""
    <<~LOCK
      GIT
        remote: https://github.com/example/my_plugin
        revision: e89b66efc58574f8005986aced0da4168456449d
        specs:
          my_plugin (0.5.0)
            rake

      GEM
        remote: https://rubygems.org/
        specs:
          nokogiri (1.19.7-arm64-darwin)
          rake (13.3.0)

      PLATFORMS
        arm64-darwin

      DEPENDENCIES
        my_plugin!

      #{checksums_section}BUNDLED WITH
         #{bundler}
    LOCK
  end

  def test_lockfile_check_passes_a_lockfile_with_every_checksum
    write("Gemfile.lock", lockfile)
    danger_in(".", added: [], modified: ["Gemfile.lock"]) do |danger|
      danger.fail_on_gemfile_locks_without_checksums
      assert_empty danger.failures
    end
  end

  def test_lockfile_check_fails_a_lockfile_without_checksums
    write("Gemfile.lock", lockfile(checksums: nil))
    danger_in(".", added: [], modified: ["Gemfile.lock"]) do |danger|
      danger.fail_on_gemfile_locks_without_checksums
      assert_equal 1, danger.failures.size
    end
  end

  def test_lockfile_check_names_a_gem_without_a_checksum
    write("Gemfile.lock", lockfile(checksums: ["rake (13.3.0)"]))
    danger_in(".", added: ["Gemfile.lock"]) do |danger|
      danger.fail_on_gemfile_locks_without_checksums
      assert_equal 1, danger.failures.size
      assert_includes danger.failures.first, "nokogiri (1.19.7-arm64-darwin)"
    end
  end

  def test_lockfile_check_fails_a_bundler_older_than_2_6
    write("Gemfile.lock", lockfile(bundler: "2.5.23"))
    danger_in(".", added: [], modified: ["Gemfile.lock"]) do |danger|
      danger.fail_on_gemfile_locks_without_checksums
      assert_equal 1, danger.failures.size
    end
  end

  def test_lockfile_check_reads_a_nested_lockfile_from_an_sdk_folder
    write("sdk/example/Gemfile.lock", lockfile(checksums: nil))
    danger_in("sdk", added: [], modified: ["sdk/example/Gemfile.lock"]) do |danger|
      danger.fail_on_gemfile_locks_without_checksums
      assert_equal 1, danger.failures.size
    end
  end

  def test_lockfile_check_ignores_another_folders_lockfile
    write("other/Gemfile.lock", lockfile(checksums: nil))
    danger_in("sdk", added: [], modified: ["other/Gemfile.lock"]) do |danger|
      danger.fail_on_gemfile_locks_without_checksums
      assert_empty danger.failures
    end
  end

  def test_lockfile_check_ignores_an_unchanged_lockfile
    write("Gemfile.lock", lockfile(checksums: nil))
    danger_in(".", added: [], modified: ["Gemfile"]) do |danger|
      danger.fail_on_gemfile_locks_without_checksums
      assert_empty danger.failures
    end
  end
end
