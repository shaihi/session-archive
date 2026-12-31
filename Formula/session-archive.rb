class SessionArchive < Formula
  desc "Moves Claude Code conversations to iCloud Drive or OneDrive and back"
  homepage "https://github.com/shaihi/session-archive"
  url "https://github.com/shaihi/session-archive.git",
      tag:      "v1.0.0",
      revision: "dc292ad18970b2abb5ab305bfaf8abc059584b09"
  license "MIT"

  depends_on xcode: ["16.0", :build]
  depends_on macos: :sequoia

  def install
    system "scripts/install.sh", "--homebrew"
    prefix.install "dist/Session Archive.app"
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
