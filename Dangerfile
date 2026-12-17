require 'shellwords'

#### GITHUB LABEL CHECK
def fail_if_no_supported_label_found
  supported_types = ["feat", "fix", "RevenueCatUI", "next_release", "dependencies", "phc_dependencies", "other"]
  supported_types += supported_types.map { |type| "pr:#{type}" }

  supported_labels_in_pr = supported_types & github.pr_labels
  no_supported_label = supported_labels_in_pr.empty?
  only_revenuecatui = supported_labels_in_pr == ["pr:RevenueCatUI"]

  if no_supported_label || only_revenuecatui
    fail_message = if only_revenuecatui
                     "The PR is tagged with pr:RevenueCatUI only. Please add another appropriate label."
                   else
                     "Label the PR using one of the change type labels. If you are not sure which label to use, choose *pr:other*."
                   end
    fail(fail_message)
    markdown <<-MARKDOWN
  | Label | Description |
  |-------|-------------|
  | *pr:feat* | A new feature. Use along with pr:breaking to force a major release. |
  | *pr:fix* | A bug fix. Use along with pr:force_minor to force a minor release. |
  | *pr:other* | Other changes. Catch-all for anything that doesn't fit the above categories. Releases that only contain this label will not be released. Use along with pr:force_patch, or pr:force_minor to force a patch or minor release. |
  | *pr:RevenueCatUI* | Use along any other tag to mark a PR that only contains RevenueCatUI changes |
  | *pr:next_release* | Preparing a new release |
  | *pr:dependencies* | Updating a dependency |
  | *pr:phc_dependencies* | Updating purchases-hybrid-common dependency |
  | *pr:changelog_ignore* | The PR will not be included in the changelog. This label doesn't determine the type of bump of the version and must be combined with `pr:feat`, `pr:fix` or `pr:other`. |
    MARKDOWN
  end
end

#### REQUIRED LABEL MAPPINGS
# Map trigger labels to required labels that must be present.
# Supports String or Array as a value:
# "trigger" => "required"        # one required label
# "trigger" => ["r1","r2"]       # multiple required labels
REQUIRED_LABEL_MAP = {
  "feat:Customer Center" => "pr:RevenueCatUI",
  "feat:Paywall Components" => "pr:RevenueCatUI",
  "feat:PaywallV2" => "pr:RevenueCatUI",

  # Add more mappings here:
}

def fail_if_required_labels_missing
  # Normalize possible "feat: Something" vs "feat:Something"
  normalized_labels = github.pr_labels.map { |l| l.gsub(": ", ":") }

  REQUIRED_LABEL_MAP.each do |trigger, required|
    required = Array(required) # allow string or array
    has_trigger = normalized_labels.include?(trigger.gsub(": ", ":"))
    next unless has_trigger

    missing_required = required.reject { |r| normalized_labels.include?(r) }
    next if missing_required.empty?

    fail(%(PR has label "#{trigger}" but is missing required label(s): #{missing_required.map { |l| %("#{l}") }.join(", ")}.))
  end
end

#### PATHS
# Danger lists files relative to the repository root, and runs from the SDK's folder, which is a
# subfolder of the repository in the monorepo.

def repository_root
  @repository_root ||= `git rev-parse --show-toplevel`.strip
end

def sdk_folder_prefix
  @sdk_folder_prefix ||= `git rev-parse --show-prefix`.strip
end

#### PR SIZE INCREASE CHECK

# Thresholds
WARN_SIZE_INCREASE = 102_400  # 100kb
FAIL_SIZE_INCREASE = 256_000  # 250kb

# Bypass
BYPASS_LABEL = "danger-bypass-size-limit"

def check_pr_size_increase
  added_and_modified_files = git.added_files + git.modified_files
  total_size_increase = calculate_total_size_increase(added_and_modified_files)

  bypass_size_check = github.pr_labels.any? { |s| s == BYPASS_LABEL }

  if bypass_size_check
    warn("Size check is being bypassed due to the presence of the label \"#{BYPASS_LABEL}\"")
    if total_size_increase > WARN_SIZE_INCREASE
      warn("Size increase: #{'%.2f' % toKB(total_size_increase)} KB")
    end
    return
  end

  if total_size_increase > FAIL_SIZE_INCREASE
    fail("This PR increases the size of the repo by more than #{'%.2f' % toKB(FAIL_SIZE_INCREASE)} KB (increased by #{'%.2f' % toKB(total_size_increase)} KB).")
    message("You can bypass the size check failure by adding the label \"#{BYPASS_LABEL}\". Please exercise caution.")
  elsif total_size_increase > WARN_SIZE_INCREASE
    warn("This PR increases the size of the repo by more than #{'%.2f' % toKB(WARN_SIZE_INCREASE)} KB (increased by #{'%.2f' % toKB(total_size_increase)} KB).")
  end
end

def toKB(bytes)
  bytes / 1024.0
end

def calculate_total_size_increase(files)
  total_increase = 0
  files.each do |file|
    file_size_in_branch = size_of_file(file)
    file_size_in_main = size_of_file_in_main(file)
    size_increase = file_size_in_branch - file_size_in_main
    total_increase += size_increase if size_increase > 0
  end
  total_increase
end

# File size in the current branch
def size_of_file(file_path)
  full_path = File.join(repository_root, file_path)
  if File.exist?(full_path)
    File.size(full_path)
  else
    0
  end
end

# File size in main branch
def size_of_file_in_main(file)
  escaped_file = Shellwords.shellescape(file)
  if system("git cat-file -e main:#{escaped_file} 2> /dev/null")
    `git show main:#{escaped_file} 2>/dev/null | wc -c`.to_i
  else
    0
  end
end

#### GENERATED FILE GUARD
# Fail PRs that hand-edit generated files (repos pass the protected file/dir paths);
# codegen PRs bypass via `label`. 
# Not called automatically by this Dangerfile, must be called by consumers.
def fail_on_generated_edits(paths, label: "pr:auto_codegen")
  edited = (git.modified_files + git.added_files).uniq.select do |file|
    paths.any? do |path|
      path = "#{sdk_folder_prefix}#{path}"
      dir = path.end_with?("/") ? path : "#{path}/"
      file == path || file.start_with?(dir)
    end
  end
  return if edited.empty? || github.pr_labels.include?(label)

  fail(
    "This PR edits generated file(s) that must not be hand-edited: #{edited.join(', ')}. " \
    "They are produced upstream (e.g. by purchases-error-codes); automated updates carry " \
    "the `#{label}` label."
  )
end

#### DIRECT GITHUB API CALL CHECK
# Fastfiles must go through fastlane-plugin-revenuecat_internal's helper so every GitHub API call
# gets its error handling and rate-limit retries.
def fail_on_direct_github_api_calls
  fastlane_files = (git.modified_files + git.added_files).uniq.select do |file|
    file.start_with?("#{sdk_folder_prefix}fastlane/") || File.basename(file) == "Fastfile"
  end

  offending = fastlane_files.select do |file|
    diff = git.diff_for_file(file)
    next false unless diff

    diff.patch.each_line.any? do |line|
      next false unless line.start_with?("+") && !line.start_with?("+++")
      next false if line.match?(/\A\+\s*#/)

      line.match?(/\bgithub_api\b|\bGithubApiAction\b/)
    end
  end
  return if offending.empty?

  fail(
    "This PR adds direct `github_api` calls in #{offending.join(', ')}. " \
    "Use `Fastlane::Helper::GitHubHelper.github_api_call_with_retry` from " \
    "fastlane-plugin-revenuecat_internal instead."
  )
end

#### GEMFILE.LOCK CHECKSUMS
# Bundler supports the CHECKSUMS section and `bundle lock --add-checksums` from 2.6 on.
MINIMUM_CHECKSUM_BUNDLER = Gem::Version.new("2.6.0")

def fail_on_gemfile_locks_without_checksums
  lockfiles = (git.modified_files + git.added_files).uniq.select do |file|
    file.start_with?(sdk_folder_prefix) && File.basename(file) == "Gemfile.lock"
  end

  lockfiles.each do |file|
    content = File.read(File.join(repository_root, file))
    sections = content.split(/\n(?=[A-Z])/)

    gems = sections.select { |section| section.start_with?("GEM\n") }
                   .flat_map { |section| section.scan(/^    (\S+ \([^)]+\))$/).flatten }
    checksummed = sections.select { |section| section.start_with?("CHECKSUMS\n") }
                          .flat_map { |section| section.scan(/^  (\S+ \([^)]+\)) sha256=/).flatten }
    missing = gems - checksummed
    bundler = content[/^BUNDLED WITH\n\s+(\S+)/, 1]

    problems = []
    if checksummed.empty?
      problems << "it has no `CHECKSUMS` section"
    elsif missing.any?
      problems << "no checksum for #{missing.join(', ')}"
    end
    if bundler.nil? || Gem::Version.new(bundler) < MINIMUM_CHECKSUM_BUNDLER
      problems << "`BUNDLED WITH` must be #{MINIMUM_CHECKSUM_BUNDLER} or newer (run `bundle update --bundler`)"
    end
    next if problems.empty?

    fail("`#{file}` must list a checksum for every gem: #{problems.join('; ')}. " \
         "Run `bundle lock --add-checksums` to add them.")
  end
end

#### ENTRY POINT

# These rules measure the whole PR. A monorepo runs Danger once per changed SDK folder and once from
# the repository root, so only the root run checks them.
if sdk_folder_prefix.empty?
  # Fail when GitHub PR label is missing
  fail_if_no_supported_label_found

  # Fail when required label mappings are missing
  fail_if_required_labels_missing

  # Fail/warn when PR size increase exceeds threshold
  check_pr_size_increase
end

# Fail when Fastfiles call the GitHub API directly
fail_on_direct_github_api_calls

# Fail when a changed Gemfile.lock is missing gem checksums
fail_on_gemfile_locks_without_checksums
