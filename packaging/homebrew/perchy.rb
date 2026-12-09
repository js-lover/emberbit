cask "perchy" do
  version "1.0.0"
  sha256 "REPLACED_BY_PUBLISH_SH"

  url "https://github.com/js-lover/perchy/releases/download/v#{version}/Perchy-#{version}.dmg"
  name "Perchy"
  desc "Shows Claude Code, Codex and Gemini CLI sessions in the MacBook notch"
  homepage "https://github.com/js-lover/perchy"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Perchy.app"

  uninstall quit: "io.github.js-lover.perchy"

  zap trash: [
    "~/Library/Application Support/Perchy",
    "~/Library/Caches/Perchy",
    "~/Library/Preferences/io.github.js-lover.perchy.plist",
  ]

  caveats <<~EOS
    Perchy adds hooks to ~/.claude/settings.json on first run (with a backup).
    Remove them from the menu bar icon → "Uninstall hooks" before uninstalling.
  EOS
end
