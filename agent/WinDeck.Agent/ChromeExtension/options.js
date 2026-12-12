const port = document.querySelector("#port");
const status = document.querySelector('[role="status"]');
port.value = (await chrome.storage.local.get({ port: 47800 })).port;
document.querySelector("form").addEventListener("submit", async (event) => {
  event.preventDefault();
  await chrome.storage.local.set({ port: port.valueAsNumber });
  status.textContent = "Saved.";
});
