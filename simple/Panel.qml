import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "weather-plus"
  // Service.qml owns the omarchy.weather IPC target for the merged plugin.
  manageIpc: false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property var anchorItem: null
  property bool openedFromHotkey: false

  // The bar tracks the widget mounted in its slot — BarWidget.qml — not this
  // nested panel. Everything the bar identifies a panel by has to be that
  // widget: the popout coordinator (and with it the open-panel dot under the
  // pill) compares against `slot.activeItem`, and switchPanelFrom looks the
  // slot up the same way.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  // Open-Meteo's API answers curl's default User-Agent with 403 Forbidden,
  // which leaves the forecast fetch failing and the bar widget hidden.
  // Identify the caller the way the API asks and the same query answers 200.
  readonly property string openMeteoUserAgent: "omarchy-shell (+https://github.com/omacom/omarchy)"

  function resetCity() {
    if (worldCities.length === 0) { cityIndex = -1; return }
    cityIndex = worldHereIndex
  }

  property string cityWriteScript: "import json,os,sys\n"
    + "path=os.path.expanduser(\"~/.config/omarchy/shell.json\")\n"
    + "mode=sys.argv[1]\n"
    + "try:\n"
    + "    data=json.load(open(path))\n"
    + "except Exception:\n"
    + "    sys.exit(1)\n"
    + "def find(o):\n"
    + "    if isinstance(o,dict):\n"
    + "        if o.get(\"id\")==\"omarchy.elsewhen\": return o\n"
    + "        for v in o.values():\n"
    + "            r=find(v)\n"
    + "            if r is not None: return r\n"
    + "    elif isinstance(o,list):\n"
    + "        for x in o:\n"
    + "            r=find(x)\n"
    + "            if r is not None: return r\n"
    + "    return None\n"
    + "w=find(data)\n"
    + "if w is None: sys.exit(2)\n"
    + "if not isinstance(w.get(\"cities\"),list): w[\"cities\"]=[]\n"
    + "if mode==\"add\":\n"
    + "    name=sys.argv[2]; zone=sys.argv[3]; lat=float(sys.argv[4]); lon=float(sys.argv[5]); region=sys.argv[6]\n"
    + "    exists=any(c.get(\"name\")==name and abs(float(c.get(\"lat\",0))-lat)<0.01 and abs(float(c.get(\"lon\",0))-lon)<0.01 for c in w[\"cities\"])\n"
    + "    if not exists: w[\"cities\"].append({\"name\":name,\"zone\":zone,\"lat\":lat,\"lon\":lon,\"region\":region})\n"
    + "elif mode==\"remove\":\n"
    + "    idx=int(sys.argv[2])\n"
    + "    if 0<=idx<len(w[\"cities\"]): del w[\"cities\"][idx]\n"
    + "elif mode==\"reorder\":\n"
    + "    frm=int(sys.argv[2]); to=int(sys.argv[3])\n"
    + "    if 0<=frm<len(w[\"cities\"]) and 0<=to<len(w[\"cities\"]):\n"
    + "        item=w[\"cities\"].pop(frm)\n"
    + "        w[\"cities\"].insert(to,item)\n"
    + "tmp=path+\".tmp\"\n"
    + "json.dump(data,open(tmp,\"w\"),indent=2,ensure_ascii=False)\n"
    + "open(tmp,\"a\").write(\"\\n\")\n"
    + "os.replace(tmp,path)\n"

  Process {
    id: cityWriteProc
    onExited: function(exitCode) {
      if (exitCode !== 0) console.log("cityWriteProc exit", exitCode)
      else worldClockFile.reload()
    }
  }

  function removeWorldCity(index) {
    if (cityWriteProc.running) return
    cityWriteProc.command = ["python3", "-c", root.cityWriteScript, "remove", String(index)]
    cityWriteProc.running = true
  }

  function reorderWorldCity(fromIndex, toIndex) {
    if (cityWriteProc.running) return
    cityWriteProc.command = ["python3", "-c", root.cityWriteScript, "reorder", String(fromIndex), String(toIndex)]
    cityWriteProc.running = true
  }

  function addWorldCity(place) {
    if (!place) return
    if (cityWriteProc.running) return
    cityWriteProc.command = ["python3", "-c", root.cityWriteScript, "add", String(place.name), String(place.timezone || ""), String(place.latitude), String(place.longitude), String(place.region || "")]
    cityWriteProc.running = true
  }

  function open() {
    openedFromHotkey = false
    root.controller.show()
    resetCity()
    locationFile.reload()
    worldClockFile.reload()
    root.refresh()
  }

  function openFromHotkey() {
    openedFromHotkey = true
    root.controller.show()
    resetCity()
    locationFile.reload()
    worldClockFile.reload()
    root.refresh()
  }

  function close() {
    if (root.editingLocation) root.cancelEditingLocation()
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  // The footer hands over to the full Weather Plus forecast and radar view,
  // owned by the bar widget that hosts this popup.
  function openDetails() {
    if (root.hostWidget && typeof root.hostWidget.openDetails === "function")
      root.hostWidget.openDetails()
  }

  // Parsed wttr.in j1 response. Kept on failure so stale data stays visible.
  property var report: null
  property var dailyForecastReport: null

  // Configured location, read from the weather.json state file (owned by
  // omarchy-weather-location). The watch makes hand edits take effect live.
  property var configuredLocationState: ({ name: "", latitude: null, longitude: null })
  readonly property string configuredLocation: configuredLocationState.name

  // Cities tracked in the world clock (Elsewhen). The weather view can step
  // through them with the footer's prev/next buttons.
  property var worldCities: []
  property int worldHereIndex: 0
  property int cityIndex: -1
  readonly property var selectedWorldCity: (cityIndex >= 0 && cityIndex < worldCities.length) ? worldCities[cityIndex] : null
  onCityIndexChanged: {
    if (root.hostWidget && typeof root.hostWidget.onWeatherCityChanged === "function")
      root.hostWidget.onWeatherCityChanged(selectedWorldCity)
  }

  // City editor (world-clock cities)
  property bool cityEditorOpen: false
  property bool draggingCity: false
  property string editorTab: "display"
  property string citySearchText: ""
  property var citySearchResults: []
  property bool citySearchPending: false
  property string citySearchActive: ""

  function toggleCityEditor() { 
    if (!cityEditorOpen) worldClockFile.reload()
    cityEditorOpen = !cityEditorOpen 
  }

  function setBarDisplay(mode) {
    if (!root.bar || !root.bar.shell || typeof root.bar.shell.updateEntryInline !== "function") return
    root.bar.shell.updateEntryInline(root.moduleName || "weather-plus", { barDisplay: mode })
  }

  function toggleUnit() {
    if (!root.bar || !root.bar.shell || typeof root.bar.shell.updateEntryInline !== "function") return
    var newUnit = root.useImperial ? "metric" : "imperial"
    root.bar.shell.updateEntryInline(root.moduleName || "weather-plus", { unit: newUnit })
  }

  function setUnit(unitVal) {
    if (!root.bar || !root.bar.shell || typeof root.bar.shell.updateEntryInline !== "function") return
    root.bar.shell.updateEntryInline(root.moduleName || "weather-plus", { unit: unitVal })
  }



  // With nothing configured, where geo.omarchy.org places this network, in the
  // same shape. Kept when a later lookup fails.
  property var detectedLocationState: ({ name: "", latitude: null, longitude: null })
  property bool detectingLocation: false
  readonly property bool autoLocation: selectedWorldCity ? false : Model.isAutoLocation(configuredLocationState)
  onAutoLocationChanged: if (autoLocation) detectLocation()

  // The query is the wttr.in path segment (coordinates when known, else the
  // encoded name); empty means wttr.in's own IP auto-detect, used only when
  // geo.omarchy.org could not answer.
  readonly property var locationState: selectedWorldCity
    ? { name: selectedWorldCity.name, latitude: selectedWorldCity.latitude, longitude: selectedWorldCity.longitude }
    : Model.effectiveLocation(configuredLocationState, detectedLocationState)
  readonly property string locationQuery: Model.wttrLocationQuery(locationState.name, locationState.latitude, locationState.longitude)

  // Keep the previous report visible while the new location loads. The
  // editor remains open with a spinner, so stale data is never presented
  // under the newly configured location label.
  onLocationQueryChanged: {
    if (savingLocation) savingLocationQueryStarted = true
    forecastRetries = 0
    dailyForecastRetries = 0
    forecastProc.running = false
    dailyForecastProc.running = false
    Qt.callLater(refresh)
  }

  property FileView locationFile: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/settings/weather.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.configuredLocationState = Model.parseLocationFile(text())
    onLoadFailed: root.configuredLocationState = Model.parseLocationFile("")
  }

  // The first read can race shell startup (observed sporadically), leaving a
  // stored location unhonored until the next file write. One delayed reload
  // self-corrects; if the first read was fine it's a no-op, since identical
  // state doesn't change locationQuery and so triggers no refetch.
  Timer {
    interval: 1500
    running: true
    onTriggered: locationFile.reload()
  }

  // World-clock cities (Elsewhen): read from the shell config so we can step
  // through every tracked place. Re-read on change.
  property FileView worldClockFile: FileView {
    path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var parsed = Model.parseWorldClockCities(text())
      root.worldCities = parsed.cities
      root.worldHereIndex = parsed.hereIndex
      if (root.worldCities.length === 0) root.cityIndex = -1
      else if (root.cityIndex < 0 || root.cityIndex >= root.worldCities.length) root.cityIndex = root.worldHereIndex
    }
    onLoadFailed: { root.worldCities = []; root.cityIndex = -1 }
  }

  property int forecastRetries: 0
  property int dailyForecastRetries: 0

  // Click-to-edit state for the location label.
  property bool editingLocation: false
  property bool savingLocation: false
  property bool savingLocationQueryStarted: false
  property var locationSuggestions: []
  property int suggestionIndex: 0
  property string geocodePendingQuery: ""
  property string geocodeActiveQuery: ""

  // Shared hero/bar icon state, updated with each successful weather response.
  property string label: ""

  // wttr's current conditions when available; open-meteo's (bundled with the
  // much faster daily forecast fetch) fill the hero while wttr is in flight.
  readonly property bool hasConfiguredCoordinates: !isNaN(parseFloat(String(configuredLocationState.latitude))) && !isNaN(parseFloat(String(configuredLocationState.longitude)))
  readonly property bool hasCoordinates: !isNaN(parseFloat(String(locationState.latitude))) && !isNaN(parseFloat(String(locationState.longitude)))
  readonly property var openMeteoCurrent: Model.openMeteoCurrentCondition(dailyForecastReport)
  readonly property var current: (hasCoordinates && openMeteoCurrent) ? openMeteoCurrent : ((report && report.current_condition && report.current_condition[0]) ? report.current_condition[0] : openMeteoCurrent)
  readonly property var areaInfo: report && report.nearest_area && report.nearest_area[0] ? report.nearest_area[0] : null
  readonly property var forecastDays: buildForecastDays()
  readonly property string reportCountry: areaInfo && areaInfo.country && areaInfo.country[0] ? areaInfo.country[0].value : ""

  readonly property bool useImperial: Model.shouldUseImperial(setting("unit", ""), Qt.locale().name, reportCountry)

  // Auto-refresh interval in minutes; clamped to a sane minimum.
  readonly property int refreshMinutes: Math.max(1, parseInt(setting("refreshMinutes", 15), 10) || 15)

  readonly property string reportLocation:  (selectedWorldCity ? selectedWorldCity.name : configuredLocation) || (autoLocation ? detectedLocationState.name : "") || (areaInfo && areaInfo.areaName && areaInfo.areaName[0] ? areaInfo.areaName[0].value : "")
  readonly property string reportTempNum:   current ? displayNumber(useImperial ? current.temp_F : current.temp_C) : ""
  readonly property string tempUnit:        "°" + (useImperial ? "F" : "C")
  readonly property string reportFeels:     current ? formatTemp(useImperial ? current.FeelsLikeF : current.FeelsLikeC) : ""
  readonly property string reportWind:      current ? (useImperial ? (displayNumber(current.windspeedMiles) + " mph") : (displayNumber(current.windspeedKmph) + " km/h")) : ""
  readonly property string reportHumidity:  current ? (displayNumber(current.humidity) + "%") : ""

  // The report's numbers arrive as strings ("13"), and blank when missing.
  function displayNumber(value) {
    if (value === undefined || value === null || value === "") return ""
    return Commons.I18n.formatNumber(value)
  }

  function refresh() {
    // Each full refresh cycle gets a fresh retry budget, so an earlier
    // exhausted round (e.g. waking with the network still down) doesn't
    // starve retries for the rest of the session.
    forecastRetries = 0
    dailyForecastRetries = 0
    // Until geo.omarchy.org answers there is nothing to ask for: wait for it
    // rather than have wttr.in look this machine up. Its answer, or its
    // failure, refreshes again.
    if (detectingLocation && locationQuery === "") return
    if (!forecastProc.running) forecastProc.running = true
    // With coordinates this fetches open-meteo right away — no need to wait
    // for the slow wttr response. Without them it's a no-op until wttr
    // reports the area.
    refreshDailyForecast(null)
  }

  function detectLocation() {
    if (locationProc.running) return
    detectingLocation = true
    locationProc.running = true
  }

  function refreshDailyForecast(sourceReport) {
    if (dailyForecastProc.running) return

    var lat = parseFloat(String(root.locationState.latitude))
    var lon = parseFloat(String(root.locationState.longitude))
    if (isNaN(lat) || isNaN(lon)) {
      var area = sourceReport && sourceReport.nearest_area && sourceReport.nearest_area[0] ? sourceReport.nearest_area[0] : root.areaInfo
      if (!area) return
      lat = parseFloat(String(area.latitude || ""))
      lon = parseFloat(String(area.longitude || ""))
    }
    if (isNaN(lat) || isNaN(lon)) return

    var url = "https://api.open-meteo.com/v1/forecast"
      + "?latitude=" + encodeURIComponent(String(lat))
      + "&longitude=" + encodeURIComponent(String(lon))
      + "&daily=weather_code,temperature_2m_max,temperature_2m_min"
      + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"
      + "&forecast_days=4"
      + "&timezone=auto"
    dailyForecastProc.command = ["curl", "-fsS", "--max-time", "5", "-A", root.openMeteoUserAgent, url]
    dailyForecastProc.running = true
  }

  // ---- Location editing. Clicking the location label swaps it for a search
  //      field; picking a geocoded suggestion persists name + coordinates to
  //      the module's shell.json entry. An empty commit returns to auto.
  // The search field lives in the panel's lazily built content.
  function locationInput() {
    return panel.loadedContent ? panel.loadedContent.locationField : null
  }

  function startEditingLocation() {
    editingLocation = true
    savingLocation = false
    savingLocationQueryStarted = false
    locationSuggestions = []
    suggestionIndex = 0
    Qt.callLater(function() {
      var locationField = root.locationInput()
      if (!locationField) return
      locationField.text = root.configuredLocation
      locationField.selectAll()
      locationField.forceActiveFocus()
    })
  }

  function cancelEditingLocation() {
    editingLocation = false
    savingLocation = false
    savingLocationQueryStarted = false
    locationSuggestions = []
    geocodeDebounce.stop()
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  function commitLocation() {
    var locationField = root.locationInput()
    if (!locationField) return
    var location = Model.locationCommit(locationField.text, locationSuggestions, suggestionIndex)
    if (location.name === "") {
      clearLocation()
      return
    }
    savingLocation = true
    savingLocationQueryStarted = false
    configuredLocationState = {
      name: location.name,
      latitude: location.latitude,
      longitude: location.longitude
    }
    persistLocation(location.name, location.latitude, location.longitude)
  }

  function clearLocation() {
    persistLocation("", null, null)
    cancelEditingLocation()
  }

  function pickSuggestion(suggestion) {
    if (!suggestion) return
    savingLocation = true
    savingLocationQueryStarted = false
    configuredLocationState = {
      name: suggestion.name,
      latitude: suggestion.latitude,
      longitude: suggestion.longitude
    }
    persistLocation(suggestion.name, suggestion.latitude, suggestion.longitude)
  }

  function finishSavingLocation() {
    if (savingLocation && savingLocationQueryStarted) cancelEditingLocation()
  }

  function persistLocation(name, latitude, longitude) {
    if (name && latitude !== null && longitude !== null)
      locationSaveProc.command = ["omarchy-weather-location", "--set", name, latitude + "," + longitude]
    else if (name)
      locationSaveProc.command = ["omarchy-weather-location", "--set", name]
    else
      locationSaveProc.command = ["omarchy-weather-location", "--clear"]
    locationSaveProc.running = true
  }

  // Debounced geocoding. Only one curl runs at a time; if the query moved on
  // while a fetch was in flight, the latest query is fetched right after.
  function requestGeocode() {
    var locationField = root.locationInput()
    var query = locationField ? locationField.text.trim() : ""
    if (query.length < 2) {
      locationSuggestions = []
      return
    }
    geocodePendingQuery = query
    if (!geocodeProc.running) startGeocode()
  }

  function startGeocode() {
    geocodeActiveQuery = geocodePendingQuery
    geocodeProc.command = ["curl", "-fsS", "--max-time", "5", "-A", root.openMeteoUserAgent,
      "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(geocodeActiveQuery) + "&count=5&language=en&format=json"]
    geocodeProc.running = true
  }

  function buildForecastDays() {
    return Model.buildForecastDays(report, dailyForecastReport, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function openMeteoForecastDays() {
    return Model.openMeteoForecastDays(dailyForecastReport, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function wttrNextForecastDays() {
    return Model.wttrNextForecastDays(report, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function isFutureForecastDate(dateString) {
    return Model.isFutureForecastDate(dateString, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function roundedTemp(value) {
    return Model.roundedTemp(value)
  }

  function celsiusToFahrenheit(value) {
    return Model.celsiusToFahrenheit(value)
  }

  function formatTemp(value) {
    return Model.formatTemp(value, useImperial, Commons.I18n.formatNumber)
  }

  function dayName(dateString) {
    var locale = Qt.locale(Commons.I18n.formatLocale)
    return Model.dayName(dateString, function(date) { return locale.standaloneDayName(date.getDay(), Locale.LongFormat) })
  }

  // Bare degree value (no unit letter), used in the forecast row.
  function bareTempForDay(day, kind) {
    return Model.bareTempForDay(day, kind, useImperial, Commons.I18n.formatNumber)
  }

  // Representative icon for a forecast day: the hourly entry nearest noon.
  function dayIcon(day) {
    return Model.dayIcon(day)
  }

  function iconForOpenMeteoCode(code) {
    return Model.iconForOpenMeteoCode(code)
  }

  // Mirrors omarchy-weather-icon's wttr.in code → nerd-font glyph mapping.
  function iconForCode(code, night) {
    return Model.iconForCode(code, night)
  }

  Process {
    id: forecastProc
    command: ["curl", "-fsS", "--max-time", "10", "https://wttr.in/" + root.locationQuery + "?format=j1"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (!raw) {
          root.scheduleForecastRetry()
          return
        }
        try {
          var parsed = JSON.parse(raw)
          root.report = parsed
          if (!root.hasConfiguredCoordinates)
            root.label = Model.provisionalCurrentIcon(parsed.current_condition && parsed.current_condition[0], root.label)
          root.forecastRetries = 0
          if (Model.weatherResponseCompletesSave(root.hasConfiguredCoordinates, "wttr"))
            root.finishSavingLocation()
          // Known coordinates already drove the fast open-meteo fetch from
          // refresh(); only a name, or wttr's own IP lookup, needs the area
          // wttr reported.
          if (!root.hasCoordinates)
            root.refreshDailyForecast(parsed)
        } catch (e) {
          // Keep last-good report visible, but try again shortly.
          root.scheduleForecastRetry()
        }
      }
    }
  }

  // wttr.in can be slow or flaky, especially for a location it hasn't
  // cached yet. Retry a few times before leaving it to the refresh timer.
  function scheduleForecastRetry() {
    if (forecastRetries >= 3) return
    forecastRetries++
    forecastRetryTimer.restart()
  }

  Timer {
    id: forecastRetryTimer
    interval: 2500
    onTriggered: if (!forecastProc.running) forecastProc.running = true
  }

  // With configured coordinates this fetch is the only thing that updates the
  // bar icon, so a dropped response (e.g. waking before the network is back)
  // must retry rather than wait out the refresh timer with a stale icon.
  function scheduleDailyForecastRetry() {
    if (dailyForecastRetries >= 3) return
    dailyForecastRetries++
    dailyForecastRetryTimer.restart()
  }

  Timer {
    id: dailyForecastRetryTimer
    interval: 2500
    onTriggered: root.refreshDailyForecast(null)
  }

  Process {
    id: dailyForecastProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (!raw) {
          root.scheduleDailyForecastRetry()
          return
        }
        try {
          var parsed = JSON.parse(raw)
          var parsedCurrent = Model.openMeteoCurrentCondition(parsed)
          root.dailyForecastReport = parsed
          root.label = Model.currentIcon(parsedCurrent, root.label)
          root.dailyForecastRetries = 0
          if (Model.weatherResponseCompletesSave(root.hasConfiguredCoordinates, "open-meteo"))
            root.finishSavingLocation()
        } catch (e) {
          // Keep last-good daily forecast visible, but try again shortly.
          root.scheduleDailyForecastRetry()
        }
      }
    }
  }

  Process {
    id: geocodeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.locationSuggestions = root.editingLocation ? Model.parseGeocodingResults(text) : []
        root.suggestionIndex = 0
        if (root.geocodePendingQuery !== root.geocodeActiveQuery) Qt.callLater(root.startGeocode)
      }
    }
  }

  Timer {
    id: geocodeDebounce
    interval: 300
    onTriggered: root.requestGeocode()
  }

  Process {
    id: cityGeocodeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseGeocodingResults(text)
        var filtered = []
        for (var i = 0; i < parsed.length; i++) {
          var r = parsed[i]
          var exists = false
          for (var j = 0; j < root.worldCities.length; j++) {
            var c = root.worldCities[j]
            if (c.name === r.name && Math.abs(c.latitude - r.latitude) < 0.01 && Math.abs(c.longitude - r.longitude) < 0.01) { exists = true; break }
          }
          if (!exists) filtered.push(r)
        }
        root.citySearchResults = filtered
        root.citySearchPending = false
        if (root.citySearchText !== root.citySearchActive) Qt.callLater(root.requestCityGeocode)
      }
    }
  }

  Timer {
    id: cityGeocodeDebounce
    interval: 300
    onTriggered: root.requestCityGeocode()
  }

  function requestCityGeocode() {
    var query = (root.citySearchText || "").trim()
    if (query === "") { root.citySearchResults = []; root.citySearchPending = false; return }
    root.citySearchPending = true
    root.citySearchActive = query
    if (!cityGeocodeProc.running) {
      cityGeocodeProc.command = ["curl", "-fsS", "--max-time", "5", "-A", root.openMeteoUserAgent,
        "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(query) + "&count=10&language=en&format=json"]
      cityGeocodeProc.running = true
    }
  }

  Process {
    id: locationSaveProc
    onExited: function(exitCode) {
      if (exitCode !== 0 || !root.savingLocation) return

      // FileView handles changed locations. Explicitly refresh here too so
      // saving the already-active location cannot strand the spinner.
      locationFile.reload()
      if (!root.savingLocationQueryStarted) {
        root.savingLocationQueryStarted = true
        root.forecastRetries = 0
        root.dailyForecastRetries = 0
        forecastProc.running = false
        dailyForecastProc.running = false
        Qt.callLater(root.refresh)
      }
    }
  }

  // Omarchy's own lookup: city and coordinates from Cloudflare's view of
  // this network, in weather.json's shape.
  Process {
    id: locationProc
    command: ["curl", "-fsS", "--max-time", "4", "https://geo.omarchy.org/"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.detectingLocation = false
        var detected = Model.parseLocationFile(text)
        var query = Model.wttrLocationQuery(detected.name, detected.latitude, detected.longitude)
        // A new place changes locationQuery, which refreshes. An unchanged
        // one was already fetched; a failure keeps the last place, or with
        // none falls back to wttr.in's own lookup.
        if (query !== "" && query !== root.locationQuery)
          root.detectedLocationState = detected
        else if (root.locationQuery === "")
          root.refresh()
      }
    }
  }

  // Refetch the moment NetworkManager reports full internet connectivity, so a
  // slow Wi-Fi join at boot or wake doesn't leave the bar empty until the next
  // scheduled refresh. Restarting the timer fetches at once (triggeredOnStart)
  // and counts the next scheduled refresh from there.
  readonly property bool online: Networking.connectivity === NetworkConnectivity.Full
  onOnlineChanged: if (online) refreshTimer.restart()

  Timer {
    id: refreshTimer
    interval: root.refreshMinutes * 60 * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (root.autoLocation) root.detectLocation()
      root.refresh()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    // Anchor under the widget rather than the middle of the bar, so the
    // popup follows wherever the widget is placed.
    centerOnBar: false
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(480))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias locationField: locationField
      implicitHeight: weatherColumn.implicitHeight
      anchors.fill: parent
      blocked: root.editingLocation
      onReturnRequested: root.startEditingLocation()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: weatherScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: weatherColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: weatherColumn
          width: weatherScroll.width
          spacing: Style.space(14)

      // ---- Hero row: big icon + temp on the left; location and stats stacked on the right.
      Item {
        width: parent.width
        height: Math.max(heroLeft.height, heroRight.height)

        Row {
          id: heroLeft
          anchors.left: parent.left
          anchors.leftMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(16)

          Text {
            id: heroIcon
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 5
            text: root.label || "—"
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            // Decorative condition emoji; intentionally larger than the
            // Style.font.* scale's displayLarge (28).
            font.pixelSize: 64
          }

          Item {
            anchors.verticalCenter: parent.verticalCenter
            width: tempRow.implicitWidth
            height: tempRow.implicitHeight

            Row {
              id: tempRow
              anchors.fill: parent
              spacing: Style.space(2)
              LayoutMirroring.enabled: false

              Text {
                id: tempBig
                textFormat: Text.PlainText
                text: root.reportTempNum || "—"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: 56
                font.bold: true
              }
              Text {
                textFormat: Text.PlainText
                text: root.current ? root.tempUnit : ""
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.display
                anchors.top: tempBig.top
                anchors.topMargin: Style.space(10)
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.toggleUnit()
            }
          }
        }

        Column {
          id: heroRight
          x: heroLeft.x + heroLeft.width + Style.space(22)
          width: Math.min(Style.space(200), Math.max(Style.space(120), parent.width - x - Style.space(20)))
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(12)

          Row {
            visible: !root.editingLocation && root.reportLocation !== ""
            anchors.left: parent.left
            anchors.leftMargin: Style.space(0)
            spacing: Style.space(6)

            TapHandler {
              onTapped: root.startEditingLocation()
            }
            HoverHandler {
              cursorShape: Qt.PointingHandCursor
            }

            Text {
              text: ""  // nf-fa-map_marker
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.body
              anchors.verticalCenter: parent.verticalCenter
            }
            Text {
              textFormat: Text.PlainText
              text: (root.reportLocation || "").toUpperCase()
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.body
              font.letterSpacing: 1
              anchors.verticalCenter: parent.verticalCenter
              elide: Text.ElideRight
              width: Math.min(implicitWidth, Style.space(150))
            }
          }

          TextField {
            id: locationField
            visible: root.editingLocation
            width: parent.width
            rightPadding: horizontalPadding + locationEditActions.width + Style.space(8)
            enabled: !root.savingLocation
            placeholderText: Commons.I18n.t("weather.searchCity")
            foreground: root.bar.foreground
            font.family: root.bar.fontFamily

            onTextChanged: if (root.editingLocation && !root.savingLocation) geocodeDebounce.restart()

            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) {
                root.cancelEditingLocation()
                event.accepted = true
              } else if (event.key === Qt.Key_Down) {
                if (root.suggestionIndex < root.locationSuggestions.length - 1) root.suggestionIndex++
                event.accepted = true
              } else if (event.key === Qt.Key_Up) {
                if (root.suggestionIndex > 0) root.suggestionIndex--
                event.accepted = true
              } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.commitLocation()
                event.accepted = true
              }
            }

            // Reset a saved city back to IP auto-detect or cancel editing
            // without changing it. While a committed location is loading, the
            // spinner occupies the same box.
            Row {
              id: locationEditActions
              visible: !root.savingLocation
              anchors.right: parent.right
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              PanelActionButton {
                visible: root.configuredLocation !== ""
                iconText: "󰆤"
                tooltipText: Commons.I18n.t("weather.useAutoLocation")
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                onClicked: root.clearLocation()
              }

              PanelActionButton {
                iconText: "✕"
                fontSize: Style.font.bodySmall
                tooltipText: Commons.I18n.t("common.cancel")
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                onClicked: root.cancelEditingLocation()
              }
            }

            Text {
              visible: root.savingLocation
              textFormat: Text.PlainText
              anchors.centerIn: locationEditActions
              text: "󰦖"
              font.family: root.bar.fontFamily
              color: Qt.darker(root.bar.foreground, 1.4)
              font.pixelSize: Style.font.bodySmall

              RotationAnimator on rotation {
                running: root.savingLocation && !Style.reduceMotion
                from: 0; to: 360
                duration: Style.duration(800)
                loops: Animation.Infinite
              }
            }
          }

          Flow {
            id: weatherStats
            visible: !!root.current
            width: Style.space(200)
            spacing: Style.space(12)

            Column {
              spacing: Style.space(5)
              Text {
                text: Commons.I18n.t("weather.feels")
                textFormat: Text.PlainText
                color: Qt.darker(root.bar.foreground, 1.5)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: 1
              }
              Text {
                textFormat: Text.PlainText
                text: root.reportFeels
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.title
              }
            }

            Column {
              spacing: Style.space(5)
              Text {
                text: Commons.I18n.t("weather.wind")
                textFormat: Text.PlainText
                color: Qt.darker(root.bar.foreground, 1.5)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: 1
              }
              Text {
                textFormat: Text.PlainText
                text: root.reportWind
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.title
              }
            }

            Column {
              spacing: Style.space(5)
              Text {
                text: Commons.I18n.t("weather.humid")
                textFormat: Text.PlainText
                color: Qt.darker(root.bar.foreground, 1.5)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: 1
              }
              Text {
                textFormat: Text.PlainText
                text: root.reportHumidity
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.title
              }
            }
          }
        }
      }

      // ---- Geocoding suggestions while the location is being edited.
      Column {
        visible: root.editingLocation && !root.savingLocation && root.locationSuggestions.length > 0
        width: parent.width
        spacing: 0

        Repeater {
          model: root.locationSuggestions

          Rectangle {
            required property var modelData
            required property int index
            width: parent.width
            height: suggestionRow.implicitHeight + Style.space(12)
            radius: Style.cornerRadius
            color: index === root.suggestionIndex ? Style.hoverFillFor(root.bar.foreground, Commons.Color.accent) : "transparent"

            Row {
              id: suggestionRow
              anchors.left: parent.left
              anchors.leftMargin: Style.space(16)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                text: modelData.name
                color: index === root.suggestionIndex ? Style.hoverStateColor(root.bar.foreground, Commons.Color.accent) : root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.body
              }
              Text {
                textFormat: Text.PlainText
                visible: text !== ""
                text: modelData.description
                color: Qt.darker(root.bar.foreground, 1.5)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.bodySmall
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onPositionChanged: root.suggestionIndex = index
              onClicked: root.pickSuggestion(modelData)
            }
          }
        }
      }

      Text {
        visible: !root.current
        text: Commons.I18n.t("weather.fetching")
        textFormat: Text.PlainText
        color: Qt.darker(root.bar.foreground, 1.5)
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.italic: true
      }

      // ---- Divider between current conditions and forecast.
      Rectangle {
        visible: root.forecastDays.length > 0
        width: parent.width
        height: Style.spacing.hairline
        color: root.bar.foreground
        opacity: 0.12
      }

      // ---- Forecast row: each cell has the day icon left of a day-name + hi/lo column.
      //      Wrapped in an Item so the block of cells can be centered within the popup.
      Item {
        visible: root.forecastDays.length > 0
        width: parent.width
        height: forecastRow.height

        Row {
          id: forecastRow
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: Style.space(44)

          Repeater {
            model: root.forecastDays

            Row {
              required property var modelData
              required property int index
              spacing: Style.space(10)

              Text {
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                text: root.dayIcon(modelData)
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.display
              }

              Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                  textFormat: Text.PlainText
                  text: root.dayName(modelData.date).toUpperCase()
                  color: Qt.darker(root.bar.foreground, 1.4)
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 1
                }

                Row {
                  spacing: Style.space(6)

                  Text {
                    textFormat: Text.PlainText
                    text: root.bareTempForDay(modelData, "max")
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.body
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: root.bareTempForDay(modelData, "min")
                    color: Qt.darker(root.bar.foreground, 1.5)
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.body
                  }
                }
              }
            }
          }
        }
      }

      // ---- Footer: hand over to the full Weather Plus forecast and radar view.
      Rectangle {
        width: parent.width
        height: Style.spacing.hairline
        color: root.bar.foreground
        opacity: 0.12
      }

      Item {
        width: parent.width
        height: detailsButton.implicitHeight + Style.space(4)
        LayoutMirroring.enabled: Commons.I18n.rightToLeft
        LayoutMirroring.childrenInherit: true

        // World-clock city stepper (only when Elsewhen cities exist).
        Row {
          id: cityStepper
          visible: root.worldCities.length > 1
          anchors.left: parent.left
          anchors.leftMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)

          Button {
            id: prevCityButton
            text: "‹"
            fontSize: Style.font.body
            horizontalPadding: Style.space(8)
            verticalPadding: Style.space(4)
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            bordered: true
            focusable: true
            onClicked: {
              if (root.worldCities.length === 0) return
              root.cityIndex = (root.cityIndex - 1 + root.worldCities.length) % root.worldCities.length
            }
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.worldCities.length > 0 ? ((root.cityIndex >= 0 ? root.cityIndex + 1 : 1) + "/" + root.worldCities.length) : ""
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Button {
            id: nextCityButton
            text: "›"
            fontSize: Style.font.body
            horizontalPadding: Style.space(8)
            verticalPadding: Style.space(4)
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            bordered: true
            focusable: true
            onClicked: {
              if (root.worldCities.length === 0) return
              root.cityIndex = (root.cityIndex + 1) % root.worldCities.length
            }
          }
        }

        Button {
          id: detailsButton
          anchors.right: parent.right
          anchors.rightMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          text: strings.t("details")
          iconText: "󰍉"
          iconSize: Style.font.iconSmall
          fontSize: Style.font.bodySmall
          horizontalPadding: Style.space(10)
          verticalPadding: Style.space(4)
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          bordered: true
          focusable: true
          onClicked: root.openDetails()
        }
      }
    }
      // ---- Settings gear: edit world-clock cities (fixed top-right).
      Button {
        id: citySettingsButton
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        text: "⚙"
        fontSize: Style.font.body
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(4)
        foreground: root.bar.foreground
        fontFamily: root.bar.fontFamily
        bordered: true
        focusable: true
        onClicked: root.toggleCityEditor()
      }

      // ---- City editor overlay.
      Rectangle {
        id: cityEditorOverlay
        visible: root.cityEditorOpen
        anchors.fill: parent
        color: Commons.Color.popups.background
        z: 10
        onVisibleChanged: if (visible) worldClockFile.reload()

        Column {
          anchors.fill: parent
          anchors.margins: Style.space(16)
          spacing: Style.space(10)

          // Header with close (X) fixed
          Item {
            width: parent.width
            height: Style.space(28)

            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: "✕"
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.title
              MouseArea {
                anchors.fill: parent
                anchors.margins: -Style.space(6)
                cursorShape: Qt.PointingHandCursor
                onClicked: root.cityEditorOpen = false
              }
            }
          }

          // Tabs (fixed)
          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(10)

            Rectangle {
              width: displayTabText.implicitWidth + Style.space(20)
              height: displayTabText.implicitHeight + Style.space(10)
              radius: height / 2
              color: root.editorTab === "display"
                ? Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.2)
                : "transparent"
              border.width: root.editorTab === "display" ? 0 : 1
              border.color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.3)
              Text {
                id: displayTabText
                anchors.centerIn: parent
                text: strings.t("appearanceTab")
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.body
                font.bold: root.editorTab === "display"
              }
              MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.editorTab = "display" }
            }

            Rectangle {
              width: citiesTabText.implicitWidth + Style.space(20)
              height: citiesTabText.implicitHeight + Style.space(10)
              radius: height / 2
              color: root.editorTab === "cities"
                ? Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.2)
                : "transparent"
              border.width: root.editorTab === "cities" ? 0 : 1
              border.color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.3)
              Text {
                id: citiesTabText
                anchors.centerIn: parent
                text: strings.t("cities")
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.body
                font.bold: root.editorTab === "cities"
              }
              MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.editorTab = "cities" }
            }
          }

          // Divider
          Rectangle {
            width: parent.width
            height: Style.spacing.hairline
            color: root.bar.foreground
            opacity: 0.18
          }

          Flickable {
            width: parent.width
            height: parent.height - (Style.space(28) + Style.space(10) + (displayTabText.implicitHeight + Style.space(10)) + Style.spacing.hairline + Style.space(10) * 4)
            contentWidth: width
            contentHeight: configContentCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            Column {
              id: configContentCol
              width: parent.width
              spacing: Style.space(14)

          // Display tab content
          Column {
            visible: root.editorTab === "display"
            width: parent.width
            spacing: Style.space(14)

            Text {
              text: "BAR DISPLAY"
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
            }

            Row {
              spacing: Style.space(8)
              Repeater {
                model: ["icon", "temperature", "icon+temperature"]
                Rectangle {
                  required property string modelData
                  width: labelText2.implicitWidth + Style.space(20)
                  height: labelText2.implicitHeight + Style.space(10)
                  radius: Style.cornerRadius
                  color: root.setting("barDisplay", "icon") === modelData
                    ? Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.22)
                    : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.06)
                  border.width: 1
                  border.color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, root.setting("barDisplay", "icon") === modelData ? 0.5 : 0.25)

                  Text {
                    id: labelText2
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: modelData === "icon" ? "Icon" : modelData === "temperature" ? "Temp" : "Icon + Temp"
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: root.setting("barDisplay", "icon") === modelData
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.setBarDisplay(modelData)
                  }
                }
              }
            }

            Rectangle {
              width: parent.width
              height: Style.spacing.hairline
              color: root.bar.foreground
              opacity: 0.15
            }

            Text {
              text: strings.t("temperatureUnit").toUpperCase()
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
            }

            Row {
              spacing: Style.space(8)
              Repeater {
                model: [{label: "Auto", val: ""}, {label: "°C", val: "metric"}, {label: "°F", val: "imperial"}]
                Rectangle {
                  required property var modelData
                  width: unitLabel.implicitWidth + Style.space(20)
                  height: unitLabel.implicitHeight + Style.space(10)
                  radius: Style.cornerRadius
                  color: root.setting("unit", "") === modelData.val
                    ? Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.22)
                    : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.06)
                  border.width: 1
                  border.color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, root.setting("unit", "") === modelData.val ? 0.5 : 0.25)

                  Text {
                    id: unitLabel
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: modelData.label
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: root.setting("unit", "") === modelData.val
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.setUnit(modelData.val)
                  }
                }
              }
            }

            Text {
              text: strings.t("tapTempToggle")
              color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.6)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
              width: parent.width
            }
          }

          // Cities tab content
          Column {
            visible: root.editorTab === "cities"
            width: parent.width
            spacing: Style.space(14)

            Text {
              text: strings.t("cities").toUpperCase()
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
            }

            // Current cities (scrollable).
            Flickable {
              width: parent.width
              height: Math.min(contentHeight, Style.space(180))
              contentWidth: width
              contentHeight: citiesColumn.implicitHeight
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              interactive: !root.draggingCity && contentHeight > height

              Column {
                id: citiesColumn
                width: parent.width
                spacing: Style.space(6)

                Repeater {
                  model: root.worldCities
                  Row {
                    required property var modelData
                    required property int index
                    width: parent.width
                    spacing: Style.space(8)

                    // Drag handle
                    Item {
                      width: Style.space(18)
                      height: handleText.implicitHeight
                      anchors.verticalCenter: parent.verticalCenter
                      Text {
                        id: handleText
                        anchors.centerIn: parent
                        text: "≡"
                        color: Qt.darker(root.bar.foreground, 1.6)
                        font.family: root.bar.fontFamily
                        font.pixelSize: Style.font.body
                      }
                      MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.OpenHandCursor
                        property real startY: 0
                        property real startMouseY: 0
                        onPressed: function(mouse) {
                          root.draggingCity = true
                          startY = parent.parent.y
                          startMouseY = mouse.y
                        }
                        onPositionChanged: function(mouse) {
                          if (pressed) parent.parent.y = startY + (mouse.y - startMouseY)
                        }
                        onReleased: function(mouse) {
                          var rowH = parent.parent.height + citiesColumn.spacing
                          var newIndex = Math.round(parent.parent.y / rowH)
                          newIndex = Math.max(0, Math.min(root.worldCities.length - 1, newIndex))
                          if (newIndex !== index) root.reorderWorldCity(index, newIndex)
                          parent.parent.y = 0
                          root.draggingCity = false
                        }
                      }
                    }

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: modelData.name
                      color: root.bar.foreground
                      font.family: root.bar.fontFamily
                      font.pixelSize: Style.font.body
                      elide: Text.ElideRight
                      width: parent.width - Style.space(90)
                    }
                    Button {
                      text: "×"
                      fontSize: Style.font.body
                      horizontalPadding: Style.space(6)
                      verticalPadding: Style.space(2)
                      foreground: root.bar.foreground
                      fontFamily: root.bar.fontFamily
                      bordered: true
                      onClicked: root.removeWorldCity(index)
                    }
                  }
                }
              }
            }

            Text {
              text: "ADD CITY"
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
            }

            // Search to add
            TextField {
              id: citySearchField
              width: parent.width
              placeholderText: strings.t("searchCityPlaceholder")
              foreground: root.bar.foreground
              font.family: root.bar.fontFamily
              onTextChanged: {
                root.citySearchText = text
                cityGeocodeDebounce.restart()
              }
            }

            Repeater {
              model: root.citySearchResults
              Row {
                required property var modelData
                width: parent.width
                spacing: Style.space(8)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: modelData.name + (modelData.description ? " — " + modelData.description : "")
                  color: root.bar.foreground
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                  width: parent.width - Style.space(80)
                }
                Button {
                  text: "+"
                  fontSize: Style.font.body
                  horizontalPadding: Style.space(6)
                  verticalPadding: Style.space(2)
                  foreground: root.bar.foreground
                  fontFamily: root.bar.fontFamily
                  bordered: true
                  onClicked: {
                    root.addWorldCity({ name: modelData.name, latitude: modelData.latitude, longitude: modelData.longitude, timezone: modelData.timezone, region: modelData.description })
                    citySearchField.text = ""
                  }
                }
              }
            }
          }

          }
        }
      }
    }
  }
}
}
}
