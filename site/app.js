(() => {
  const wallets = [
    { chain: "Bitcoin (BTC)", addr: "bc1q6wtv7efs5j9p5gu693slp5xm5nn43dc44vjq6l" },
    { chain: "Ethereum / BNB / Arbitrum", addr: "0x352C5B5d9ac6fd1EAfFc8d795b0A0C7dD50299e6" },
    { chain: "Solana (SOL)", addr: "6Em2Fxx36s8xn58TrCyakvmar6HzgnNpeAcGY5JC3qpo" },
    { chain: "TRON (TRX)", addr: "TW24DFNYZsaWzKMJ8Fzxf119ENz1wXRd6z" },
    { chain: "Dogecoin (DOGE)", addr: "DP7YSU4cn9DNQZf7rit3aoDFTQe16L4VDz" },
    { chain: "Aptos (APT)", addr: "0x9b634e2f1f4ac53331ae295a9483a4454b66f5cb7f4eef47a68bf6d3653f06b4" },
  ];

  const cryptoDialog = document.getElementById("cryptoDialog");
  const cryptoList = document.getElementById("cryptoList");

  for (const w of wallets) {
    const li = document.createElement("li");
    li.className = "crypto-row";

    const meta = document.createElement("div");
    meta.className = "crypto-meta";
    const chain = document.createElement("span");
    chain.className = "crypto-chain";
    chain.textContent = w.chain;
    const addr = document.createElement("span");
    addr.className = "crypto-addr";
    addr.textContent = w.addr;
    meta.append(chain, addr);

    const copyBtn = document.createElement("button");
    copyBtn.type = "button";
    copyBtn.className = "copy-btn";
    copyBtn.textContent = "Copy";
    copyBtn.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(w.addr);
        copyBtn.textContent = "Copied";
      } catch {
        copyBtn.textContent = "Manual";
      }
      setTimeout(() => {
        copyBtn.textContent = "Copy";
      }, 1400);
    });

    li.append(meta, copyBtn);
    cryptoList.append(li);
  }

  document.getElementById("openCryptoBtn").addEventListener("click", () => {
    cryptoDialog.showModal();
  });

  if (!("closedBy" in HTMLDialogElement.prototype)) {
    cryptoDialog.addEventListener("click", (event) => {
      if (event.target !== cryptoDialog) return;
      const rect = cryptoDialog.getBoundingClientRect();
      const inside =
        rect.top <= event.clientY &&
        event.clientY <= rect.top + rect.height &&
        rect.left <= event.clientX &&
        event.clientX <= rect.left + rect.width;
      if (!inside) cryptoDialog.close();
    });
  }

  const waitlistForm = document.getElementById("waitlistForm");
  const waitlistFeedback = document.getElementById("waitlistFeedback");
  waitlistForm.addEventListener("submit", (event) => {
    event.preventDefault();
    const email = document.getElementById("waitlistEmail").value.trim();
    if (!email) return;
    waitlistFeedback.textContent = `Saved locally (${email}).`;
    waitlistForm.reset();
  });
})();
