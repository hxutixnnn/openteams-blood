import os
import shutil
import subprocess


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    binary = os.path.join(root, "openteams-blood")
    render_path = os.path.join(root, "p0-9-render.png")
    shared_path = "/Users/tienguyen/OpenBot/Shared/openteams-blood-p0-9.png"

    res = subprocess.run([binary, "--e2e-links-emoji"], capture_output=True, text=True, timeout=15)
    assert res.returncode == 0, f"e2e-links-emoji failed: {res.returncode}\nstdout: {res.stdout}\nstderr: {res.stderr}"
    assert "links_emoji ok" in res.stdout, res.stdout
    print("PASS links-emoji-shortcodes-mentions-deeplinks")

    if os.path.exists(render_path):
        os.remove(render_path)
    render = subprocess.run([binary, "--headless-render", render_path, "--frames", "3"], capture_output=True, text=True, timeout=30)
    assert render.returncode == 0, f"headless render failed: {render.stdout}\n{render.stderr}"
    assert os.path.exists(render_path) and os.path.getsize(render_path) > 10000
    with open(render_path, "rb") as f:
        sig = f.read(8)
    assert sig == b"\x89PNG\r\n\x1a\n", sig
    os.makedirs(os.path.dirname(shared_path), exist_ok=True)
    shutil.copy2(render_path, shared_path)
    print(f"PASS headless-render: {render_path} -> {shared_path}")


if __name__ == "__main__":
    main()
