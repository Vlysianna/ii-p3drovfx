pragma Singleton

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string provider: "wallhaven" // "wallhaven" | "blapples" | "naive" | "unsplash" | "pexels"
    property string resolution: "1080p"   // "1080p" | "2K" | "4K"
    property string query: ""
    property string colorGroup: ""
    property string category: "general"
    property string purity: "sfw"
    property bool loading: false
    property bool appending: false
    property int page: 1
    property string seed: ""
    property var results: []
    property int totalPages: 0

    property var _naiveFullResults: []
    property var _blapplesFullResults: []
    property int localPageSize: 24

    signal fetched()
    signal fetchError(string message)

    readonly property string unsplashClientId: KeyringStorage.keyringData?.apiKeys?.unsplash ?? ""
    readonly property string wallhavenApiKey: KeyringStorage.keyringData?.apiKeys?.wallhaven ?? ""
    readonly property string pexelsApiKey: KeyringStorage.keyringData?.apiKeys?.pexels ?? ""

    readonly property bool hasUnsplashKey: unsplashClientId.length > 0
    readonly property bool hasPexelsKey: pexelsApiKey.length > 0

    readonly property string downloadDir: `${FileUtils.trimFileProtocol(Directories.pictures)}/Wallpapers`

    readonly property string blapplesJsonUrl: "https://raw.githubusercontent.com/Blapples/wallpapers/main/wallpapers.json"
    readonly property string blapplesPagesBase: "https://raw.githubusercontent.com/Blapples/wallpapers/main/"
    readonly property string blapplesFullBase: "https://raw.githubusercontent.com/Blapples/wallpapers/main/"

    readonly property string naiveJsonUrl: "https://raw.githubusercontent.com/na-ive/wallpapers/gh-pages/wallpapers.json"
    readonly property string naivePagesBase: "https://raw.githubusercontent.com/na-ive/wallpapers/gh-pages/"
    readonly property string naiveFullBase: "https://raw.githubusercontent.com/na-ive/wallpapers/main/"

    readonly property var resolutionMap: ({
        "wallhaven": {
            "1080p": "1920x1080",
            "2K": "2560x1440",
            "4K": "3840x2160",
        },
        "unsplash": {
            "1080p": "&w=1920&h=1080&fit=crop",
            "2K": "&w=2560&h=1440&fit=crop",
            "4K": "&w=3840&h=2160&fit=crop",
        },
        "pexels": {
            "1080p": "&w=1920&h=1080&fit=crop",
            "2K": "&w=2560&h=1440&fit=crop",
            "4K": "&w=3840&h=2160&fit=crop",
        },
    })

    // Watch ~/Pictures/Wallpapers so "Installed" badges update automatically
    FolderListModel {
        id: installedFolderModel
        folder: Qt.resolvedUrl("file://" + root.downloadDir)
        showDirs: false
        showDotAndDotDot: false
        nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.bmp"]
        onCountChanged: root._installedRevision++
    }
    property int _installedRevision: 0

    readonly property var installedFileSet: {
        void root._installedRevision;
        const set = new Set();
        for (let i = 0; i < installedFolderModel.count; i++) {
            const name = installedFolderModel.get(i, "fileName");
            if (name) set.add(String(name));
        }
        return set;
    }

    function fileNameForItem(item) {
        if (!item) return "";
        const urlLower = String(item.full ?? "").toLowerCase().split("?")[0];
        const ext = urlLower.includes(".png") ? "png"
            : urlLower.includes(".webp") ? "webp"
            : "jpg";
        return `${item.provider}-${item.id}.${ext}`;
    }

    function localPathForItem(item) {
        const fname = fileNameForItem(item);
        return fname ? `${root.downloadDir}/${fname}` : "";
    }

    function isInstalled(item) {
        if (!item) return false;
        const fname = fileNameForItem(item);
        if (root.installedFileSet.has(fname)) return true;
        // Also match Wallhaven downloads saved as wallhaven_<id>.<ext>
        if (item.provider === "wallhaven" && item.id) {
            const exts = ["jpg", "png", "webp", "jpeg"];
            for (const e of exts) {
                if (root.installedFileSet.has(`wallhaven_${item.id}.${e}`)) return true;
                if (root.installedFileSet.has(`wallhaven-${item.id}.${e}`)) return true;
            }
        }
        return false;
    }

    function fetch() {
        root.page = 1;
        root.seed = "";
        root.appending = false;
        root.results = [];
        _doFetch();
    }

    function nextPage() {
        if (root.loading || root.page >= root.totalPages) return;
        root.page += 1;
        root.appending = true;
        if (root.provider === "blapples") {
            _emitLocalPage(root._blapplesFullResults);
        } else if (root.provider === "naive") {
            _emitLocalPage(root._naiveFullResults);
        } else {
            _doFetch();
        }
    }

    function _doFetch() {
        root.loading = true;
        if (root.provider === "wallhaven") _fetchWallhaven();
        else if (root.provider === "unsplash") _fetchUnsplash();
        else if (root.provider === "pexels") _fetchPexels();
        else if (root.provider === "blapples") _fetchStream("blapples", root.blapplesJsonUrl);
        else if (root.provider === "naive") _fetchStream("naive", root.naiveJsonUrl);
    }

    function _fetchStream(providerName, jsonUrl) {
        if (streamProc.running) streamProc.running = false;
        if (providerName === "naive") root._naiveFullResults = [];
        else root._blapplesFullResults = [];
        streamProc.provider = providerName;
        streamProc.items = [];
        const scriptPath = `${FileUtils.trimFileProtocol(Directories.config)}/quickshell/ii/scripts/wallpapers/stream-wallpapers.py`;
        streamProc.command = ["python3", scriptPath, jsonUrl];
        streamProc.running = true;
    }

    function _matchesLocalFilters(item) {
        if (root.colorGroup !== "") {
            const groups = (item.color_groups ?? []).map(g => String(g).toLowerCase());
            if (!groups.includes(root.colorGroup.toLowerCase())) return false;
        }
        if (root.query.trim() !== "") {
            const q = root.query.trim().toLowerCase();
            if (!String(item.filename ?? "").toLowerCase().includes(q)) return false;
        }
        return true;
    }

    function _pushLocalItem(mapped) {
        const list = streamProc.items;
        list.push(mapped);
        if (streamProc.provider === "naive") root._naiveFullResults = list;
        else root._blapplesFullResults = list;

        if (list.length <= root.localPageSize) {
            root.appending = list.length > 1;
            root.results = root.results.concat([mapped]);
            root.fetched();
        }
    }

    function _emitLocalPage(source) {
        root.loading = false;
        const start = (root.page - 1) * root.localPageSize;
        const end = start + root.localPageSize;
        const slice = source.slice(start, end);
        root.results = root.results.concat(slice);
        root.fetched();
    }

    function _fetchWallhaven() {
        const catMap = { "general": "100", "anime": "010", "people": "001" };
        const purMap = { "sfw": "100", "sketchy": "010", "nsfw": "001" };
        const cats = catMap[root.category] ?? "111";
        const pur = purMap[root.purity] ?? "100";
        const res = root.resolutionMap["wallhaven"][root.resolution] ?? "1920x1080";
        const sorting = root.query === "" ? "random" : "relevance";

        let url = `https://wallhaven.cc/api/v1/search`
            + `?categories=${cats}`
            + `&purity=${pur}`
            + `&atleast=${res}`
            + `&sorting=${sorting}`
            + `&page=${root.page}`;

        if (root.query !== "") url += `&q=${encodeURIComponent(root.query)}`;
        if (sorting === "random" && root.seed !== "") url += `&seed=${root.seed}`;
        if (root.wallhavenApiKey !== "") url += `&apikey=${root.wallhavenApiKey}`;

        _runCurl("wallhaven", url, []);
    }

    function _fetchUnsplash() {
        if (root.unsplashClientId === "") {
            root.loading = false;
            root.fetchError("Unsplash API key not set");
            return;
        }
        const q = root.query !== "" ? root.query : (root.category !== "general" ? root.category : "wallpaper landscape");
        const url = `https://api.unsplash.com/search/photos`
            + `?query=${encodeURIComponent(q)}`
            + `&orientation=landscape`
            + `&per_page=24`
            + `&page=${root.page}`;
        _runCurl("unsplash", url, ["-H", `Authorization: Client-ID ${root.unsplashClientId}`]);
    }

    function _fetchPexels() {
        if (root.pexelsApiKey === "") {
            root.loading = false;
            root.fetchError("Pexels API key not set");
            return;
        }
        const q = root.query !== "" ? root.query : (root.category !== "general" ? root.category : "wallpaper landscape");
        const url = `https://api.pexels.com/v1/search`
            + `?query=${encodeURIComponent(q)}`
            + `&orientation=landscape`
            + `&per_page=24`
            + `&page=${root.page}`;
        _runCurl("pexels", url, ["-H", `Authorization: ${root.pexelsApiKey}`]);
    }

    function _runCurl(providerName, url, extraArgs) {
        if (fetchProc.running) fetchProc.running = false;
        fetchProc.provider = providerName;
        fetchProc.command = ["curl", "-s", "-L"].concat(extraArgs).concat([url]);
        fetchProc.running = true;
    }

    function _parseWallhaven(raw) {
        try {
            const json = JSON.parse(raw);
            if (!json.data) {
                root.fetchError(json.error ?? "Wallhaven unexpected response");
                return;
            }
            if (json.meta?.seed) root.seed = json.meta.seed;
            root.totalPages = json.meta?.last_page ?? 1;
            const mapped = json.data.map(item => ({
                id: item.id,
                thumb: item.thumbs?.large ?? item.thumbs?.original ?? item.thumbs?.small ?? "",
                full: item.path,
                provider: "wallhaven",
                title: item.id,
                author: "",
                authorUrl: "",
                likes: item.favorites ?? 0,
                width: item.dimension_x ?? 0,
                height: item.dimension_y ?? 0,
                avgColor: (item.colors && item.colors.length > 0) ? item.colors[0] : "",
                colorGroups: [],
                downloadLocation: "",
            }));
            root.results = root.appending ? root.results.concat(mapped) : mapped;
            root.fetched();
        } catch (e) {
            root.fetchError("JSON parse error: " + e.message);
        }
    }

    function _parseUnsplash(raw) {
        try {
            const json = JSON.parse(raw);
            if (!json.results) {
                root.fetchError(json.errors?.[0] ?? "Unsplash unexpected response");
                return;
            }
            root.totalPages = json.total_pages ?? 1;
            const resParams = root.resolutionMap["unsplash"][root.resolution] ?? "&w=1920&h=1080&fit=crop";
            const mapped = json.results.map(item => ({
                id: item.id,
                thumb: item.urls.small,
                full: item.urls.raw + resParams + "&q=90&fm=jpg",
                provider: "unsplash",
                title: item.alt_description ?? item.description ?? item.id,
                author: item.user?.name ?? "",
                authorUrl: item.user?.links?.html ?? "",
                likes: item.likes ?? 0,
                width: item.width ?? 0,
                height: item.height ?? 0,
                avgColor: item.color ?? "",
                colorGroups: [],
                downloadLocation: item.links?.download_location ?? "",
            }));
            root.results = root.appending ? root.results.concat(mapped) : mapped;
            root.fetched();
        } catch (e) {
            root.fetchError("JSON parse error: " + e.message);
        }
    }

    function _parsePexels(raw) {
        try {
            const json = JSON.parse(raw);
            if (!json.photos) {
                root.fetchError(json.error ?? "Pexels unexpected response");
                return;
            }
            root.totalPages = Math.ceil((json.total_results ?? 24) / 24);
            const resParams = root.resolutionMap["pexels"][root.resolution] ?? "&w=1920&h=1080&fit=crop";
            const mapped = json.photos.map(item => ({
                id: String(item.id),
                thumb: item.src.medium,
                full: item.src.original + "?auto=compress&cs=tinysrgb" + resParams,
                provider: "pexels",
                title: item.alt ?? String(item.id),
                author: item.photographer ?? "",
                authorUrl: item.photographer_url ?? "",
                likes: 0,
                width: item.width ?? 0,
                height: item.height ?? 0,
                avgColor: item.avg_color ?? "",
                colorGroups: [],
                downloadLocation: "",
            }));
            root.results = root.appending ? root.results.concat(mapped) : mapped;
            root.fetched();
        } catch (e) {
            root.fetchError("JSON parse error: " + e.message);
        }
    }

    function _mapBlapples(item) {
        const filename = String(item.filename);
        const baseName = filename.replace(/\.[^.]+$/, "");
        const dims = String(item.resolution ?? "").split("x");
        const w = parseInt(dims[0], 10) || 0;
        const h = parseInt(dims[1], 10) || 0;
        return {
            id: baseName,
            thumb: root.blapplesPagesBase + String(item.thumbnail ?? item.preview ?? filename),
            full: root.blapplesFullBase + encodeURIComponent(filename),
            provider: "blapples",
            title: baseName.replace(/[-_]+/g, " ").replace(/\b\w/g, c => c.toUpperCase()),
            author: "",
            authorUrl: "",
            likes: 0,
            width: w,
            height: h,
            avgColor: item.color ?? "",
            colorGroups: (item.color_groups ?? []).map(g => String(g).toLowerCase()),
            downloadLocation: "",
        };
    }

    function _mapNaive(item) {
        const filename = String(item.filename);
        const baseName = filename.replace(/\.[^.]+$/, "");
        const dims = String(item.resolution ?? "").split("x");
        const w = parseInt(dims[0], 10) || 0;
        const h = parseInt(dims[1], 10) || 0;
        return {
            id: baseName,
            thumb: root.naivePagesBase + String(item.thumbnail ?? item.preview ?? filename),
            full: root.naiveFullBase + encodeURIComponent(filename),
            provider: "naive",
            title: baseName.replace(/[-_]+/g, " ").replace(/\b\w/g, c => c.toUpperCase()),
            author: "",
            authorUrl: "",
            likes: 0,
            width: w,
            height: h,
            avgColor: item.color ?? "",
            colorGroups: item.color_groups ?? [],
            downloadLocation: "",
        };
    }

    Process {
        id: streamProc
        property string provider: ""
        property var items: []

        stdout: SplitParser {
            onRead: line => {
                try {
                    const raw = JSON.parse(line);
                    if (!root._matchesLocalFilters(raw)) return;
                    root._pushLocalItem(streamProc.provider === "naive" ? root._mapNaive(raw) : root._mapBlapples(raw));
                } catch (e) {}
            }
        }

        onExited: (exitCode) => {
            root.loading = false;
            const count = streamProc.items.length;
            root.totalPages = Math.max(1, Math.ceil(count / root.localPageSize));
            if (count === 0) {
                if (exitCode !== 0) {
                    root.fetchError(`${streamProc.provider} stream exited with code ${exitCode}`);
                    return;
                }
                root.appending = false;
                root.results = [];
                root.fetched();
            }
        }
    }

    Process {
        id: fetchProc
        property string provider: ""
        property string buffer: ""

        onRunningChanged: {
            if (running) buffer = "";
        }

        stdout: SplitParser {
            onRead: data => {
                fetchProc.buffer += data;
            }
        }

        onExited: (exitCode) => {
            root.loading = false;
            if (exitCode !== 0) {
                root.fetchError("curl exited with code " + exitCode);
                return;
            }
            if (fetchProc.provider === "wallhaven") root._parseWallhaven(fetchProc.buffer);
            else if (fetchProc.provider === "unsplash") root._parseUnsplash(fetchProc.buffer);
            else if (fetchProc.provider === "pexels") root._parsePexels(fetchProc.buffer);
        }
    }
}
