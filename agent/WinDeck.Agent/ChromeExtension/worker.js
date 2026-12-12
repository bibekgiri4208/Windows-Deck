import { openShortcutIds } from "./match.js";

let socket;
let rules = [];
let reportTimer;
let reconnectTimer;
let reportSequence = 0;
let connecting = false;

async function connect() {
  if (connecting || socket) return;
  clearTimeout(reconnectTimer);
  connecting = true;
  try {
    const { port } = await chrome.storage.local.get({ port: 47800 });
    const connection = new WebSocket(`ws://127.0.0.1:${port}/chrome-tabs`);
    socket = connection;
    rules = [];
    let heartbeat;
    connection.onopen = () => {
      queueReport();
      heartbeat = setInterval(queueReport, 15000);
    };
    connection.onmessage = ({ data }) => {
      rules = JSON.parse(data);
      queueReport();
    };
    connection.onclose = () => {
      clearInterval(heartbeat);
      if (socket === connection) socket = null;
      reconnectTimer = setTimeout(connect, 2500);
    };
  } finally {
    connecting = false;
  }
}

function queueReport() {
  if (socket?.readyState !== WebSocket.OPEN) {
    void connect();
    return;
  }
  clearTimeout(reportTimer);
  reportTimer = setTimeout(sendReport, 80);
}

async function sendReport() {
  const connection = socket;
  const sequence = ++reportSequence;
  const tabs = await chrome.tabs.query({});
  if (connection !== socket || connection?.readyState !== WebSocket.OPEN || sequence !== reportSequence) return;
  // Never transmit browser history, titles, or the open tab URLs.
  connection.send(JSON.stringify(openShortcutIds(rules, tabs.map((tab) => tab.url))));
}

chrome.tabs.onUpdated.addListener((_, change) => {
  if (change.url || change.status === "complete") queueReport();
});
chrome.tabs.onCreated.addListener(queueReport);
chrome.tabs.onRemoved.addListener(queueReport);
chrome.tabs.onReplaced.addListener(queueReport);
chrome.runtime.onStartup.addListener(connect);
chrome.runtime.onInstalled.addListener(connect);
chrome.alarms.onAlarm.addListener(connect);
chrome.storage.onChanged.addListener((changes) => {
  if (!changes.port) return;
  if (socket) socket.close();
  else void connect();
});

void chrome.alarms.create("win-deck-reconnect", { periodInMinutes: 0.5 });
void connect();
