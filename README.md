RevenueCat's Danger file. Used for checking PRs on SDK projects. Used together with Danger. More info can be found here: http://danger.systems.

Checks for certain rules and warns if needed. Some rules can be disabled by using // danger:disable rule_name.

## Rules

- Check to see if the PR is labeled with one of the supported GitHub PR labels
- Check to see if the PR increases the size of the repo (in bytes) by more than thresholds defined in the file.
- Check that a changed `Gemfile.lock` lists a checksum for every gem (`bundle lock --add-checksums`).

In a monorepo, Danger runs from each SDK folder and from the repository root. The label and size rules measure the whole PR, so they only run from the repository root: its Dangerfile has to import this one too. The other rules check the changed files and run from every folder, so the root run also sees the files of every SDK folder.

## Tests

`ruby test/dangerfile_test.rb`

## License

RevenueCat's Dangerfile is released under an MIT license. See the License file for more information.
