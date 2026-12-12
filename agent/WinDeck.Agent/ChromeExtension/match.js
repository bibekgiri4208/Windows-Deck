function website(value) {
  try {
    const url = new URL(value);
    return url.protocol === "https:" || url.protocol === "http:" ? url : null;
  } catch {
    return null;
  }
}

const withoutWww = (host) => host.replace(/^www\./, "");

function matches(rule, tab, target) {
  const host = withoutWww(target.hostname);
  if (rule.matchSite) {
    return tab.hostname === host || tab.hostname.endsWith(`.${host}`);
  }

  if (withoutWww(tab.hostname) !== host ||
      tab.port !== target.port ||
      (tab.protocol !== target.protocol && target.protocol !== "http:") ||
      tab.pathname !== target.pathname ||
      (target.hash && tab.hash !== target.hash)) {
    return false;
  }

  // The saved query parameters identify the shortcut. Additional parameters
  // added by the site should not change its status.
  const remaining = new URLSearchParams(tab.search);
  for (const [key, value] of target.searchParams) {
    if (!remaining.has(key, value)) return false;
    const values = remaining.getAll(key);
    values.splice(values.indexOf(value), 1);
    remaining.delete(key);
    for (const other of values) remaining.append(key, other);
  }
  return true;
}

export function openShortcutIds(rules, urls) {
  const tabs = urls.map(website).filter(Boolean);
  return rules.filter((rule) => {
    const target = website(rule.url);
    return target && tabs.some((tab) => matches(rule, tab, target));
  }).map((rule) => rule.id);
}
