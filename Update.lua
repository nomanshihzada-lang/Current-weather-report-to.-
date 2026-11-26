require "import"
import "java.net.URL"
import "java.io.BufferedReader"
import "java.io.InputStreamReader"
import "java.lang.Thread"
import "java.lang.StringBuilder"
import "java.lang.System"
import "java.util.ArrayList"
import "java.util.Locale"
import "android.content.Context"
import "android.content.Intent"
import "android.content.ClipData"
import "android.net.Uri"
import "android.os.Handler"
import "android.os.Looper"
import "android.app.AlertDialog"
import "android.widget.ListView"
import "android.widget.ArrayAdapter"
import "android.widget.AdapterView"
import "android.view.WindowManager"
import "android.location.LocationManager"
import "android.location.Geocoder"
import "org.json.JSONObject"

local JString = luajava.bindClass("java.lang.String")
local function jstr(s) return JString(tostring(s or "")) end

local function getCtx()
    if service then return service end
    if context then return context end
    if activity then return activity end
    if this then return this end
    local ok, app = pcall(function()
        return luajava.bindClass("android.app.ActivityThread").currentApplication()
    end)
    return ok and app or nil
end

local function say(txt)
    pcall(function()
        local s = tostring(txt or "")
        if s == "" then return end
        if service and service.speak then service.speak(s)
        elseif speak then speak(s)
        elseif announce then announce(s)
        elseif tts and tts.speak then tts.speak(s) end
    end)
end

local function onUi(fn, delay)
    pcall(function()
        local h = Handler(Looper.getMainLooper())
        local r = luajava.createProxy("java.lang.Runnable", { run = function() pcall(fn) end })
        if delay then h.postDelayed(r, delay) else h.post(r) end
    end)
end

local function filePath(name)
    local p = "/sdcard/" .. name
    pcall(function() p = getCtx().getFilesDir().getAbsolutePath() .. "/" .. name end)
    return p
end

local lang = "ur"
pcall(function()
    local f = io.open(filePath("cwr_lang.txt"), "r")
    if f then
        local v = (f:read("*a") or ""):gsub("%s+", "")
        f:close()
        if v == "ur" or v == "roman" or v == "en" or v == "hi" then lang = v end
    end
end)

local function saveLang(v)
    lang = v
    pcall(function() local f = io.open(filePath("cwr_lang.txt"), "w") if f then f:write(v) f:close() end end)
end

local homeLat, homeLon = nil, nil
pcall(function()
    local f = io.open(filePath("cwr_home.txt"), "r")
    if f then
        local s = f:read("*a") or ""
        f:close()
        local a, b = s:match("([%d%.%-]+),([%d%.%-]+)")
        if a and b then homeLat, homeLon = tonumber(a), tonumber(b) end
    end
end)

local function saveHome(lat, lon)
    homeLat, homeLon = lat, lon
    pcall(function()
        local f = io.open(filePath("cwr_home.txt"), "w")
        if f then f:write(tostring(lat) .. "," .. tostring(lon)) f:close() end
    end)
end

local function isAtHome(lat, lon)
    if not (homeLat and homeLon and lat and lon) then return false end
    local rad = math.pi / 180
    local dLat = (lat - homeLat) * rad
    local dLon = (lon - homeLon) * rad
    local a = math.sin(dLat / 2)^2 + math.cos(homeLat * rad) * math.cos(lat * rad) * math.sin(dLon / 2)^2
    return (6371000 * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))) <= 150
end

local L = {
    ur = {
        load="موجودہ جگہ اور موسم کی تفصیلات حاصل کی جا رہی ہیں، انتظار کریں۔",
        err="تازہ موسم حاصل نہیں ہو سکا، اپنا انٹرنیٹ اور لوکیشن چیک کریں۔",
        city="موجودہ جگہ", homeTag="گھر", cond="موسم", temp="درجہ حرارت", feels="محسوس",
        mm="زیادہ سے زیادہ: %d°C | کم سے کم: %d°C",
        wind="ہوا کی رفتار: %d کلومیٹر فی گھنٹہ",
        cr="بادل: %d%% | بارش کا امکان: %d%%", hum="نمی: %d%%",
        ann="مکمل رپورٹ سنیں", copy="رپورٹ کاپی کریں", copied="رپورٹ کاپی ہو گئی ہے۔",
        saveH="گھر کی لوکیشن سیو کریں", savedH="گھر کی لوکیشن سیو ہو گئی ہے۔",
        ref="ریفریش کریں", chg="Change Language", close="بند کریں", back="واپس جائیں",
        defCity="آپ کے علاقے", chgMsg="زبان اردو پر سیٹ ہو گئی ہے۔",
        fmt="آج %s کا موسم۔ %s۔ اس وقت درجہ حرارت %d ڈگری سینٹی گریڈ ہے، جبکہ %d ڈگری محسوس ہو رہا ہے۔ آج زیادہ سے زیادہ %d اور کم سے کم %d ڈگری رہے گا۔ ہوا %d کلومیٹر فی گھنٹہ، بادل %d فیصد، بارش کا امکان %d فیصد اور نمی %d فیصد ہے۔",
        w={[0]="آسمان صاف ہے",[1]="زیادہ تر صاف ہے",[2]="جزوی بادل ہیں",[3]="مکمل بادل ہیں",[45]="دھند ہے",[48]="گہری دھند ہے",[51]="ہلکی بوندا باندی",[53]="درمیانی بوندا باندی",[55]="تیز بوندا باندی",[61]="ہلکی بارش",[63]="درمیانی بارش",[65]="تیز بارش",[71]="ہلکی برف باری",[73]="درمیانی برف باری",[75]="تیز برف باری",[80]="بارش کے جھکڑ",[81]="درمیانے جھکڑ",[82]="موسلادھار بارش",[95]="گرج چمک اور طوفان",[96]="طوفان اور اولے",[99]="شدید طوفان",def="موسم عام ہے"}
    },
    roman = {
        load="Maujooda jagah aur mausam ki tafseelat hasil ki ja rahi hain, intezar karein.",
        err="Taza mausam hasil nahi ho saka, internet aur location check karein.",
        city="Maujooda Jagah", homeTag="Ghar", cond="Mausam", temp="Darja Hararat", feels="Mehsoos",
        mm="Zyada se zyada: %d°C | Kam se kam: %d°C",
        wind="Hawa ki raftar: %d km/h",
        cr="Badal: %d%% | Barish ka imkaan: %d%%", hum="Nami: %d%%",
        ann="Mukammal report sunein", copy="Report copy karein", copied="Report copy ho gayi hai.",
        saveH="Ghar ki location save karein", savedH="Ghar ki location save ho gayi hai.",
        ref="Refresh karein", chg="Change Language", close="Band karein", back="Wapis jayein",
        defCity="Aap ke ilaqay", chgMsg="Language Roman Urdu par set ho gayi hai.",
        fmt="Aaj %s ka mausam. %s. Is waqt darja hararat %d degree hai, jabke %d degree mehsoos ho raha hai. Aaj zyada se zyada %d aur kam se kam %d degree rahega. Hawa %d km/h, badal %d feesad, barish ka imkaan %d feesad aur nami %d feesad hai.",
        w={[0]="Aasman saaf hai",[1]="Zyada tar saaf hai",[2]="Juzwi badal hain",[3]="Mukammal badal hain",[45]="Dhund hai",[48]="Gehri dhund hai",[51]="Halki boonda bandi",[53]="Darmiyani boonda bandi",[55]="Tez boonda bandi",[61]="Halki barish",[63]="Darmiyani barish",[65]="Tez barish",[71]="Halki baraf bari",[73]="Darmiyani baraf bari",[75]="Tez baraf bari",[80]="Barish ke jhakar",[81]="Darmiyane jhakar",[82]="Moosladhar barish",[95]="Garaj chamak aur toofan",[96]="Toofan aur oolay",[99]="Shadeed toofan",def="Mausam aam hai"}
    },
    en = {
        load="Fetching exact location and weather report, please wait.",
        err="Could not load live weather, check internet and location.",
        city="Exact Location", homeTag="Home", cond="Condition", temp="Temperature", feels="Feels like",
        mm="High: %d°C | Low: %d°C", wind="Wind Speed: %d km/h",
        cr="Clouds: %d%% | Rain Chance: %d%%", hum="Humidity: %d%%",
        ann="Announce Full Report", copy="Copy Report", copied="Report copied.",
        saveH="Save Home Location", savedH="Home location saved.",
        ref="Refresh", chg="Change Language", close="Close", back="Back",
        defCity="your area", chgMsg="Language set to English.",
        fmt="Today's weather in %s. %s. Current temperature is %d degrees, feeling like %d degrees. High will be %d and low %d degrees. Wind %d km/h, clouds %d percent, rain chance %d percent, humidity %d percent.",
        w={[0]="Clear sky",[1]="Mainly clear",[2]="Partly cloudy",[3]="Overcast",[45]="Foggy",[48]="Dense fog",[51]="Light drizzle",[53]="Moderate drizzle",[55]="Dense drizzle",[61]="Light rain",[63]="Moderate rain",[65]="Heavy rain",[71]="Light snowfall",[73]="Moderate snowfall",[75]="Heavy snowfall",[80]="Light showers",[81]="Moderate showers",[82]="Heavy rain",[95]="Thunderstorm",[96]="Thunderstorm with hail",[99]="Severe storm",def="Normal weather"}
    },
    hi = {
        load="वर्तमान स्थान और मौसम की जानकारी प्राप्त की जा रही है, प्रतीक्षा करें।",
        err="ताजा मौसम नहीं मिल सका, इंटरनेट और लोकेशन जांचें।",
        city="वर्तमान स्थान", homeTag="घर", cond="मौसम", temp="तापमान", feels="महसूस",
        mm="अधिकतम: %d°C | न्यूनतम: %d°C", wind="हवा की गति: %d किमी/घंटा",
        cr="बादल: %d%% | बारिश की संभावना: %d%%", hum="नमी: %d%%",
        ann="पूरी रिपोर्ट सुनें", copy="रिपोर्ट कॉपी करें", copied="रिपोर्ट कॉपी हो गई है।",
        saveH="घर की लोकेशन सेव करें", savedH="घर की लोकेशन सेव हो गई है।",
        ref="रिफ्रेश करें", chg="Change Language", close="बंद करें", back="वापस जाएं",
        defCity="आपके क्षेत्र", chgMsg="भाषा हिन्दी पर सेट हो गई है।",
        fmt="आज %s का मौसम। %s। इस समय तापमान %d डिग्री है, जबकि %d डिग्री महसूस हो रहा है। आज अधिकतम %d और न्यूनतम %d डिग्री रहेगा। हवा %d किमी/घंटा, बादल %d प्रतिशत, बारिश की संभावना %d प्रतिशत और नमी %d प्रतिशत है।",
        w={[0]="आसमान साफ है",[1]="अधिकतर साफ है",[2]="आंशिक बादल हैं",[3]="पूरी तरह बादल हैं",[45]="कोहरा है",[48]="घना कोहरा है",[51]="हल्की बूंदाबांदी",[53]="मध्यम बूंदाबांदी",[55]="तेज बूंदाबांदी",[61]="हल्की बारिश",[63]="मध्यम बारिश",[65]="तेज बारिश",[71]="हल्की बर्फबारी",[73]="मध्यम बर्फबारी",[75]="तेज बर्फबारी",[80]="हल्की बौछारें",[81]="मध्यम बौछारें",[82]="मूसलाधार बारिश",[95]="गरज चमक और तूफान",[96]="तूफान और ओले",[99]="भीषण तूफान",def="मौसम सामान्य है"}
    }
}

local function tr() return L[lang] or L.ur end

local function openUrl(u)
    pcall(function()
        local i = Intent(Intent.ACTION_VIEW, Uri.parse(u))
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        getCtx().startActivity(i)
    end)
end

-- مستقل ListView ڈائیلاگ (ہوم اسکرین پر نہیں جائے گا)
local function makeListDlg(title, items, onItem)
    local ctx = getCtx()
    local list = ArrayList()
    for i = 1, #items do list.add(jstr(items[i])) end
    local lv = ListView(ctx)
    local ad = ArrayAdapter(ctx, android.R.layout.simple_list_item_1, list)
    lv.setAdapter(ad)
    local ok, b = pcall(function() return AlertDialog.Builder(ctx, 16974545) end)
    if not ok or not b then b = AlertDialog.Builder(ctx) end
    b.setTitle(jstr(title))
    b.setView(lv)
    b.setCancelable(false)
    local dlg = b.create()
    pcall(function()
        local win = dlg.getWindow()
        if win then
            if not pcall(function() win.setType(WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY) end) then
                pcall(function() win.setType(WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY) end)
            end
        end
    end)
    lv.setOnItemClickListener(luajava.createProxy("android.widget.AdapterView$OnItemClickListener", {
        onItemClick = function(p, v, pos, id)
            if onItem then onItem(pos + 1, dlg, list, ad) end
        end
    }))
    dlg.show()
    return dlg, list, ad
end

local function httpGet(u)
    local ok, res = pcall(function()
        local c = URL(u).openConnection()
        c.setConnectTimeout(8000) c.setReadTimeout(8000)
        c.setRequestProperty("User-Agent", "CurrentWeatherReport/6.0 (Android)")
        if c.getResponseCode() ~= 200 then c.disconnect() return nil end
        local r = BufferedReader(InputStreamReader(c.getInputStream(), "UTF-8"))
        local sb, line = StringBuilder(), r.readLine()
        while line ~= nil do sb.append(line) line = r.readLine() end
        r.close() c.disconnect()
        return sb.toString()
    end)
    return ok and res or nil
end

-- پاکستان کے ہر گلی، محلہ، گاؤں، چک، تحصیل اور شہر کا درست نام نکالنا
local function getExactPlaceName(lat, lon)
    local parts, seen = {}, {}
    local function addPart(v)
        if not v then return end
        v = tostring(v):gsub("^%s+", ""):gsub("%s+$", "")
        local low = v:lower()
        if v == "" or low:find("^unnamed") or v:find("^[A-Z0-9]+%+[A-Z0-9]+$") then return end
        if not seen[low] then
            seen[low] = true
            parts[#parts + 1] = v
        end
    end

    -- 1. Android Google Geocoder (پاکستانی گلی محلے اور گاؤں کے لیے بہترین)
    pcall(function()
        local list = Geocoder(getCtx(), Locale.ENGLISH).getFromLocation(lat, lon, 1)
        if list and list.size() > 0 then
            local a = list.get(0)
            addPart(a.getThoroughfare())
            addPart(a.getSubLocality())
            addPart(a.getLocality())
            addPart(a.getSubAdminArea())
        end
    end)

    -- 2. OpenStreetMap Nominatim (مزید تفصیل اور دیہات کے لیے)
    local nom = httpGet("https://nominatim.openstreetmap.org/reverse?format=json&lat="..lat.."&lon="..lon.."&zoom=18&addressdetails=1&accept-language=en")
    if nom then
        pcall(function()
            local addr = JSONObject(nom).optJSONObject("address")
            if addr then
                for _, k in ipairs({"road", "residential", "neighbourhood", "quarter", "suburb", "hamlet", "village"}) do
                    local v = addr.optString(k, "")
                    if v ~= "" then addPart(v) if #parts >= 3 then break end end
                end
                for _, k in ipairs({"town", "city", "municipality", "county", "state_district"}) do
                    local v = addr.optString(k, "")
                    if v ~= "" then addPart(v) break end
                end
            end
        end)
    end

    if #parts > 0 then return table.concat(parts, ", ") end

    local r = httpGet("https://api.bigdatacloud.net/data/reverse-geocode-client?latitude="..lat.."&longitude="..lon.."&localityLanguage=en")
    if r then
        pcall(function()
            local j = JSONObject(r)
            addPart(j.optString("locality", ""))
            addPart(j.optString("city", ""))
        end)
    end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

local function resolveLocation()
    local bestLoc, bestTime = nil, -1
    local freshLoc = nil
    pcall(function()
        local lm = getCtx().getSystemService(Context.LOCATION_SERVICE)
        for _, p in ipairs({"gps", "fused", "network", "passive"}) do
            local ok, loc = pcall(function() return lm.getLastKnownLocation(p) end)
            if ok and loc then
                local tm = loc.getTime() or 0
                if tm > bestTime then bestLoc, bestTime = loc, tm end
            end
        end
        local now = System.currentTimeMillis()
        if (not bestLoc) or ((now - bestTime) > 30000) then
            local lst = luajava.createProxy("android.location.LocationListener", {
                onLocationChanged = function(l) if l then freshLoc = l end end,
                onStatusChanged = function() end,
                onProviderEnabled = function() end,
                onProviderDisabled = function() end
            })
            onUi(function()
                for _, p in ipairs({"gps", "network"}) do
                    pcall(function()
                        if lm.isProviderEnabled(p) then
                            lm.requestLocationUpdates(p, 0, 0, lst, Looper.getMainLooper())
                        end
                    end)
                end
            end)
            local t0 = System.currentTimeMillis()
            while freshLoc == nil and (System.currentTimeMillis() - t0) < 4500 do
                Thread.sleep(100)
            end
            onUi(function() pcall(function() lm.removeUpdates(lst) end) end)
        end
    end)

    local useLoc = freshLoc or bestLoc
    if useLoc then
        local lat, lon = useLoc.getLatitude(), useLoc.getLongitude()
        return lat, lon, getExactPlaceName(lat, lon)
    end

    local r1 = httpGet("https://ipwho.is/")
    if r1 then
        local lat, lon, city
        pcall(function()
            local j = JSONObject(r1)
            if j.optBoolean("success", false) then
                lat, lon, city = j.optDouble("latitude"), j.optDouble("longitude"), j.optString("city", "")
            end
        end)
        if lat and lon then return lat, lon, city end
    end
    return nil, nil, nil
end

local mainDlg, mainList, mainAd, curData = nil, nil, nil, nil
local fetchWeather, buildItems, updateMain

buildItems = function(d)
    local t = tr()
    if not d then
        return {t.err, t.ref, t.chg, "About", t.close}, t.err, "Current Weather Report"
    end
    local baseCity = (d.city and d.city ~= "") and d.city or t.defCity
    local c = isAtHome(d.lat, d.lon) and (t.homeTag .. " (" .. baseCity .. ")") or baseCity
    local cond = t.w[d.wCode] or t.w.def
    local rep = string.format(t.fmt, c, cond, d.temp, d.feels, d.maxT, d.minT, d.wind, d.clouds, d.rain, d.hum)
    local items = {
        t.city..": "..c,
        t.cond..": "..cond,
        t.temp..": "..d.temp.."°C ("..t.feels..": "..d.feels.."°C)",
        string.format(t.mm, d.maxT, d.minT),
        string.format(t.wind, d.wind),
        string.format(t.cr, d.clouds, d.rain),
        string.format(t.hum, d.hum),
        t.ann, t.copy, t.saveH, t.ref, t.chg, "About", t.close
    }
    return items, rep, "Current Weather Report - "..c
end

local function showLangMenu()
    local items = {
        "اردو (Urdu)" .. (lang == "ur" and " ✓" or ""),
        "Roman Urdu" .. (lang == "roman" and " ✓" or ""),
        "English" .. (lang == "en" and " ✓" or ""),
        "हिन्दी (Hindi)" .. (lang == "hi" and " ✓" or ""),
        tr().back
    }
    makeListDlg("Change Language", items, function(i, dlg)
        local codes = {"ur", "roman", "en", "hi"}
        if codes[i] then
            saveLang(codes[i])
            dlg.dismiss()
            updateMain(curData, true, tr().chgMsg)
        else
            dlg.dismiss()
        end
    end)
end

local function showAbout()
    local items = {
        "Project by Awais Mari",
        "Developed by All Technology Update",
        "WhatsApp Feedback (+923117168095)",
        "All Technology Update YouTube Channel",
        "All Technology Update WhatsApp Group",
        tr().back
    }
    makeListDlg("About", items, function(i, dlg)
        if i == 1 or i == 2 then say(items[i])
        elseif i == 3 then openUrl("https://wa.me/923117168095")
        elseif i == 4 then openUrl("https://youtube.com/@0786-e9u?si=M4zXM2XWsiLR0WKg")
        elseif i == 5 then openUrl("https://chat.whatsapp.com/JGz8fgOFXth9cTWh3IRF7s?s=sw&p=a&iam=2")
        else dlg.dismiss() end
    end)
end

updateMain = function(d, autoSpeak, prefix)
    curData = d
    onUi(function()
        local items, rep, title = buildItems(d)
        if mainDlg and mainDlg.isShowing() then
            mainDlg.setTitle(jstr(title))
            mainList.clear()
            for i = 1, #items do mainList.add(jstr(items[i])) end
            mainAd.notifyDataSetChanged()
        else
            mainDlg, mainList, mainAd = makeListDlg(title, items, function(i, dlg)
                local t = tr()
                local curItems, curRep = buildItems(curData)
                if not curData then
                    if i == 1 then say(curItems[1])
                    elseif i == 2 then fetchWeather()
                    elseif i == 3 then showLangMenu()
                    elseif i == 4 then showAbout()
                    elseif i == 5 then dlg.dismiss() end
                    return
                end
                if i <= 7 then say(curItems[i])
                elseif i == 8 then say(curRep)
                elseif i == 9 then
                    pcall(function() getCtx().getSystemService(Context.CLIPBOARD_SERVICE).setPrimaryClip(ClipData.newPlainText(jstr("Weather"), jstr(curRep))) end)
                    say(t.copied)
                elseif i == 10 then
                    saveHome(curData.lat, curData.lon)
                    updateMain(curData, true, t.savedH)
                elseif i == 11 then fetchWeather()
                elseif i == 12 then showLangMenu()
                elseif i == 13 then showAbout()
                elseif i == 14 then dlg.dismiss() end
            end)
        end
        if autoSpeak then
            local sp = (prefix and prefix.." " or "")..rep
            onUi(function() say(sp) end, 700)
        end
    end)
end

fetchWeather = function()
    say(tr().load)
    Thread(luajava.createProxy("java.lang.Runnable", {
        run = function()
            local lat, lon, city = resolveLocation()
            local res = (lat and lon) and httpGet(string.format(
                "https://api.open-meteo.com/v1/forecast?latitude=%s&longitude=%s&current=temperature_2m,relative_humidity_2m,apparent_temperature,weather_code,cloud_cover,wind_speed_10m&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=auto",
                tostring(lat), tostring(lon))) or nil
            if not res then updateMain(nil, true) return end
            local ok = pcall(function()
                local root = JSONObject(res)
                local cur, day = root.getJSONObject("current"), root.getJSONObject("daily")
                updateMain({
                    lat = lat, lon = lon,
                    city = city, wCode = cur.optInt("weather_code", 0),
                    temp = math.floor(cur.optDouble("temperature_2m", 0) + 0.5),
                    feels = math.floor(cur.optDouble("apparent_temperature", 0) + 0.5),
                    hum = cur.optInt("relative_humidity_2m", 0),
                    clouds = cur.optInt("cloud_cover", 0),
                    wind = math.floor(cur.optDouble("wind_speed_10m", 0) + 0.5),
                    maxT = math.floor(day.getJSONArray("temperature_2m_max").optDouble(0, 0) + 0.5),
                    minT = math.floor(day.getJSONArray("temperature_2m_min").optDouble(0, 0) + 0.5),
                    rain = day.getJSONArray("precipitation_probability_max").optInt(0, 0)
                }, true)
            end)
            if not ok then updateMain(nil, true) end
        end
    })).start()
end

fetchWeather()
