// Copy the Homebrew install command to the clipboard.
(function () {
    const button = document.getElementById("copy");
    const hint = document.getElementById("copy-hint");
    if (!button || !hint) return;

    button.addEventListener("click", async function () {
        const command = "brew install --cask no-doze";
        try {
            await navigator.clipboard.writeText(command);
            hint.textContent = "Copied!";
        } catch (error) {
            hint.textContent = "Copy failed";
        }
        window.setTimeout(function () {
            hint.textContent = "Copy";
        }, 1600);
    });
})();
