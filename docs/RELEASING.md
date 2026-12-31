# Making a release

Navaja is not notarized, so people have to approve it once. These steps keep the rest easy.

**Once:** run `./scripts/make-signing-cert.sh`, then back up "Navaja Release" from Keychain Access. Every release must use that same certificate, or everyone has to grant Navaja's permissions again. Never share or commit it. The first time it signs, macOS asks to use the key: enter your Mac password and click Always Allow.

**Each release:**

1. Raise `MARKETING_VERSION` in `project.yml`, for each alpha too. The update check compares only the numbers, so `0.3.0-alpha.2` does not count as newer than `0.3.0-alpha.1`.
2. Build and pack. `TAG` must be the tag you will use on GitHub:

   ```sh
   make build
   TAG=v0.3.0-alpha.1 ./scripts/make-dmg.sh
   ```

3. Check the files in `build/release`, and try the DMG on a Mac that has never had Navaja.
4. Create the GitHub release with that tag. Attach the DMG and `install.sh`, and put the SHA-256 in the notes.
5. Copy `navaja.rb` to `Casks/navaja.rb` in the `homebrew-navaja` repository.
6. Remove "There is no download yet" from `docs/INSTALL.md`.
