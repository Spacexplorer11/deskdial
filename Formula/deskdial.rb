class Deskdial < Formula
  desc "Menu bar volume and brightness for monitors macOS can't adjust"
  homepage "https://github.com/Spacexplorer11/deskdial"
  url "https://github.com/Spacexplorer11/deskdial.git", tag: "v0.1.1", revision: "8561e2aab9078d8dfbe1832f9946bd7bde1e89c0"
  license "MIT"

  depends_on arch: :arm64
  depends_on macos: :golden_gate
  depends_on xcode: "27.0"

  def install
    libexec.install "build.sh", "Info.plist", "DeskDial.icon", "Sources"

    # Homebrew's sandbox hides signing certificates, and macOS asks for permissions again after each
    # build made without one. So this command, which runs outside the sandbox, does the building.
    (bin/"deskdial-install").write <<~SH
      #!/bin/bash
      # Builds DeskDial, puts it in /Applications and opens it.
      set -euo pipefail
      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      cp -R "#{opt_libexec}/." "$work"
      "$work/build.sh"
      pkill -x DeskDial || true
      while pgrep -xq DeskDial; do sleep 0.2; done
      rm -rf /Applications/DeskDial.app
      cp -R "$work/build/DeskDial.app" /Applications/
      open /Applications/DeskDial.app
      echo "DeskDial is in /Applications and running."
    SH
  end

  def caveats
    <<~EOS
      To build DeskDial and put it in Applications (repeat this after an upgrade):
        deskdial-install

      Before you uninstall, turn off "Open at login" and quit DeskDial, then
      delete /Applications/DeskDial.app.
    EOS
  end

  test do
    assert_path_exists libexec/"DeskDial.icon/icon.json"
    system "bash", "-n", bin/"deskdial-install"
  end
end
