> This repository is no longer updated. RevenueCat's SDKs now keep these rules next to their own CI configuration. The `Dangerfile` stays here for anything that still imports it.

RevenueCat's Danger file. Used for checking PRs on SDK projects. Used together with Danger. More info can be found here: http://danger.systems.

Checks for certain rules and warns if needed. Some rules can be disabled by using // danger:disable rule_name.

## Rules

- Check to see if the PR is labeled with one of the supported GitHub PR labels
- Check to see if the PR increases the size of the repo (in bytes) by more than thresholds defined in the file.
- Check that a changed `Gemfile.lock` lists a checksum for every gem (`bundle lock --add-checksums`).

## Tests

`ruby test/dangerfile_test.rb`

## License

RevenueCat's Dangerfile is released under an MIT license. See the License file for more information.
