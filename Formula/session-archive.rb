class SessionArchive < Formula
  desc "Moves Claude Code conversations to iCloud Drive or OneDrive and back"
  homepage "https://github.com/shaihi/session-archive"
  url "https://github.com/shaihi/session-archive/releases/download/v1.0.2/Session-Archive-1.0.2.zip"
  sha256 "670d24a4f19f371eba31756d24289dc39824ef007b83e5ff97d34d182149bb02"
  license "MIT"

  depends_on macos: :sequoia

  def install
    # Homebrew unpacks the zip and enters its only folder, the app itself.
    (prefix/"Session Archive.app").install "Contents"
    (bin/"session-archive").write <<~SH
      #!/bin/sh
      exec /usr/bin/open "#{opt_prefix}/Session Archive.app"
    SH
  end

  def caveats
    <<~EOS
      Open the app with: session-archive
      To also see it in Applications:
        ln -sf "#{opt_prefix}/Session Archive.app" /Applications/
    EOS
  end

  test do
    system "/usr/bin/codesign", "--verify", "--strict", prefix/"Session Archive.app"
  end
end
