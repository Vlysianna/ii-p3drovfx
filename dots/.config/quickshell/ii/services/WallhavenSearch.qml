pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Service for searching and downloading wallpapers from wallhaven.cc
 */
Singleton {
    id: root

    property bool fetching: false
    property var currentResults: []
    property var currentMeta: ({})
    property string lastError: ""
    property string currentQuery: ""
    property int currentPage: 1
    property int lastPage: 1

    property string categories: "111" // general,anime,people
    property string purity: "100"     // sfw
    property string sorting: "relevance"
    property string order: "desc"
    property string topRange: "1y"
    property string seed: ""
    property string minResolution: ""
    property string ratios: ""
    property string apiKey: ""
    property string colors: ""

    readonly property string downloadDirectory: `${FileUtils.trimFileProtocol(Directories.pictures)}/Wallpapers`
    readonly property string apiBaseUrl: "https://wallhaven.cc/api/v1"

    signal searchCompleted(var results, var meta)
    signal searchFailed(string error)
    signal wallpaperDownloaded(string wallpaperId, string localPath)

    Component.onCompleted: loadFromConfig()

    function loadFromConfig() {
        const cfg = Config.options?.wallpapers?.wallhaven;
        if (cfg) {
            categories = cfg.categories || "111";
            purity = cfg.purity || "100";
            sorting = cfg.sorting || "relevance";
            order = cfg.order || "desc";
            topRange = cfg.topRange || "1y";
            minResolution = cfg.minResolution || "";
            ratios = cfg.ratios || "";
            apiKey = cfg.apiKey || "";
            colors = cfg.colors || "";
        }
        if (!apiKey) {
            apiKey = KeyringStorage.keyringData?.apiKeys?.wallhaven ?? "";
        }
    }

    function saveToConfig() {
        const cfg = Config.options?.wallpapers?.wallhaven;
        if (cfg) {
            cfg.categories = categories;
            cfg.purity = purity;
            cfg.sorting = sorting;
            cfg.order = order;
            cfg.topRange = topRange;
            cfg.minResolution = minResolution;
            cfg.ratios = ratios;
            cfg.apiKey = apiKey;
            cfg.colors = colors;
        }
    }

    function isInstalled(wallpaper) {
        if (!wallpaper || !wallpaper.id) return false;
        const set = OnlineWallpapers.installedFileSet;
        const exts = ["jpg", "png", "webp", "jpeg"];
        for (const e of exts) {
            if (set.has(`wallhaven_${wallpaper.id}.${e}`)) return true;
            if (set.has(`wallhaven-${wallpaper.id}.${e}`)) return true;
        }
        return false;
    }

    function buildSearchUrl(query, page) {
        var params = [];
        if (query && query.trim() !== "") params.push("q=" + encodeURIComponent(query.trim()));
        if (categories) params.push("categories=" + categories);
        if (purity) params.push("purity=" + purity);
        if (sorting) params.push("sorting=" + sorting);
        if (order) params.push("order=" + order);
        if (sorting === "toplist" && topRange) params.push("topRange=" + topRange);
        if (sorting === "random" && seed) params.push("seed=" + seed);
        if (minResolution) params.push("atleast=" + minResolution);
        if (ratios) params.push("ratios=" + ratios);
        if (colors) params.push("colors=" + colors);
        const key = apiKey || (KeyringStorage.keyringData?.apiKeys?.wallhaven ?? "");
        if (key) params.push("apikey=" + encodeURIComponent(key));
        if (page && page > 1) params.push("page=" + page);
        return apiBaseUrl + "/search?" + params.join("&");
    }

    Process {
        id: searchProc
        property string output: ""
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => { searchProc.output += data; }
        }
        onExited: (exitCode) => {
            root.fetching = false;
            if (exitCode !== 0) {
                root.lastError = Translation.tr("Network request failed");
                root.searchFailed(root.lastError);
                return;
            }
            try {
                var response = JSON.parse(searchProc.output);
                if (response.error) {
                    root.lastError = response.error;
                    root.searchFailed(root.lastError);
                    return;
                }
                root.currentResults = response.data || [];
                root.currentMeta = response.meta || {};
                root.currentPage = root.currentMeta.current_page || 1;
                root.lastPage = root.currentMeta.last_page || 1;
                if (root.currentMeta.seed) root.seed = root.currentMeta.seed;
                root.lastError = "";
                root.searchCompleted(root.currentResults, root.currentMeta);
            } catch (e) {
                root.lastError = Translation.tr("Failed to parse response");
                root.searchFailed(root.lastError);
            }
        }
    }

    function search(query, page) {
        if (fetching) return;
        currentQuery = query || "";
        var targetPage = page || 1;
        if (targetPage === 1) currentResults = [];
        var url = buildSearchUrl(currentQuery, targetPage);
        fetching = true;
        lastError = "";
        searchProc.output = "";
        searchProc.command = ["curl", "-s", "-L", url];
        searchProc.running = true;
    }

    function getWallpaperUrl(wallpaper) {
        return wallpaper?.path || "";
    }

    function getThumbnailUrl(wallpaper, size) {
        if (wallpaper?.thumbs && wallpaper.thumbs[size]) return wallpaper.thumbs[size];
        if (wallpaper?.id) {
            var idPrefix = wallpaper.id.substring(0, 2);
            var sizeMap = { "small": "small", "large": "lg", "original": "orig" };
            var sizePath = sizeMap[size] || "lg";
            return "https://th.wallhaven.cc/" + sizePath + "/" + idPrefix + "/" + wallpaper.id + ".jpg";
        }
        return "";
    }

    Process {
        id: downloadProc
        property string localPath: ""
        property var callback: null
        property string wallpaperId: ""
        onExited: (exitCode) => {
            if (exitCode === 0) {
                root.wallpaperDownloaded(downloadProc.wallpaperId, downloadProc.localPath);
                if (downloadProc.callback) downloadProc.callback(true, downloadProc.localPath);
            } else {
                if (downloadProc.callback) downloadProc.callback(false, "");
            }
        }
    }

    function downloadWallpaper(wallpaper, callback) {
        var url = getWallpaperUrl(wallpaper);
        if (!url) {
            if (callback) callback(false, "");
            return;
        }
        var wallpaperId = wallpaper.id || "unknown";
        var extension = url.split('.').pop().split('?')[0] || "jpg";
        var localPath = downloadDirectory + "/wallhaven_" + wallpaperId + "." + extension;
        downloadProc.localPath = localPath;
        downloadProc.callback = callback;
        downloadProc.wallpaperId = wallpaperId;
        downloadProc.command = [
            "bash", "-c",
            `mkdir -p '${downloadDirectory}' && curl -L -s -o '${localPath}' '${url}'`
        ];
        downloadProc.running = true;
    }

    function browse(sortMode) {
        currentQuery = "";
        sorting = sortMode || "toplist";
        if (sortMode === "random") seed = "";
        saveToConfig();
        search("", 1);
    }

    function setColor(hex) {
        colors = (colors === hex) ? "" : (hex || "");
        saveToConfig();
        search(currentQuery, 1);
    }

    function reset() {
        currentResults = [];
        currentMeta = {};
        currentQuery = "";
        currentPage = 1;
        lastPage = 1;
        seed = "";
        lastError = "";
    }

    function nextPage() {
        if (currentPage < lastPage && !fetching) search(currentQuery, currentPage + 1);
    }

    function previousPage() {
        if (currentPage > 1 && !fetching) search(currentQuery, currentPage - 1);
    }

    function goToPage(page) {
        page = parseInt(page, 10);
        if (isNaN(page) || page < 1) page = 1;
        if (page > lastPage) page = lastPage;
        if (page !== currentPage && !fetching) search(currentQuery, page);
    }
}
