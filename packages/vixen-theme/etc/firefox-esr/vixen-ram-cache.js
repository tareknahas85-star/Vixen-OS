// Vixen OS v2.0: keep Firefox disk cache in RAM (/tmp tmpfs) and cut session writes.
pref("browser.cache.disk.enable", true);
pref("browser.cache.disk.parent_directory", "/tmp/firefox-cache");
pref("browser.cache.disk.capacity", 262144);
pref("browser.cache.memory.enable", true);
pref("browser.sessionstore.interval", 120000);
pref("browser.safebrowsing.downloads.enabled", false);
