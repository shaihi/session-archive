cask "session-archive" do
  version "1.2.0"
  sha256 "9946f547c79494d70f20ee45dbf4b488cf9132a7069a12a139c58628b2641d16"

  url "https://github.com/shaihi/session-archive/releases/download/v#{version}/Session-Archive-#{version}.dmg"
  name "Session Archive"
  desc "Moves Claude Code conversations to iCloud Drive or OneDrive and back"
  homepage "https://github.com/shaihi/session-archive"

  depends_on macos: :sequoia

  app "Session Archive.app"

  caveats <<~EOS
    The app is not notarized by Apple. The first time you open it, go to
    System Settings > Privacy & Security and choose Open Anyway.

    The command line tool is separate:
      brew install --formula shaihi/session-archive/session-archive
  EOS
end
