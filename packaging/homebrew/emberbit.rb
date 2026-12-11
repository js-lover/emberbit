cask "emberbit" do
  version "1.0.0"
  sha256 "3ad536af9c86986a456a303f146e08dd639dea84277ce8590a3eab3e44457a36"

  url "https://github.com/js-lover/emberbit/releases/download/v#{version}/Emberbit-#{version}.dmg"
  name "Emberbit"
  desc "Shows Claude Code, Codex, Gemini CLI and Antigravity sessions in the MacBook notch"
  homepage "https://github.com/js-lover/emberbit"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Emberbit.app"

  uninstall quit: "io.github.js-lover.emberbit"

  zap trash: [
    "~/Library/Application Support/Emberbit",
    "~/Library/Caches/Emberbit",
    "~/Library/Preferences/io.github.js-lover.emberbit.plist",
  ]

  caveats <<~EOS
    Emberbit adds hooks to ~/.claude/settings.json on first run (with a backup).
    Remove them from the menu bar icon → "Uninstall hooks" before uninstalling.
  EOS
end
