local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local Players = game:GetService("Players")

local LocalPlayer = Players.LocalPlayer

local userId = "165036bb-f914-46e6-af79-5242b4c06454"
local secretKey = "JBSPmSayoIbazSIgCPpmxULzHhJioX0MTH05j7qOH8rHLMUTVFhh"
local placeId = game.PlaceId

local TELEPORT_COOLDOWN = 40
local CHECK_DELAY = 1
local MIN_SPROUT_SECONDS = 30
local MAX_PLAYERS = 4
local RECENT_LIMIT = 5

getgenv().BSS_VISITED_JOB_IDS = getgenv().BSS_VISITED_JOB_IDS or {}
getgenv().BSS_RECENT_JOB_IDS = getgenv().BSS_RECENT_JOB_IDS or {}
getgenv().BSS_SERVER_JOIN_TIME = getgenv().BSS_SERVER_JOIN_TIME or tick()

local VISITED = getgenv().BSS_VISITED_JOB_IDS
local RECENT = getgenv().BSS_RECENT_JOB_IDS

local function isSprout(server)
    return tostring(server.type or "") == "Sprout"
end

local function isVicious(server)
    return tostring(server.type or "") == "Vicious"
end

local function getRemainingSeconds(server)
    if not server.expiryAt then
        return math.huge
    end

    local expiry = tonumber(server.expiryAt)
    if not expiry then
        return math.huge
    end

    return expiry - os.time()
end

local function getPriority(server)
    local rarity = tostring(server.rarity or "")

    if isSprout(server) and rarity == "Supreme" then
        return 100
    elseif isSprout(server) and rarity == "Legendary" then
        return 90
    elseif isVicious(server) and server.gifted == true then
        return 80
    elseif isSprout(server) and rarity == "Festive" then
        return 70
    elseif isSprout(server) and rarity == "Gummy" then
        return 60
    elseif isVicious(server) then
        return 50
    elseif isSprout(server) and rarity == "Epic" then
        return 40
    elseif isSprout(server) and rarity == "Rare" then
        return 30
    end

    return 0
end

local function isInRecent(jobId)
    for _, v in ipairs(RECENT) do
        if v == jobId then
            return true
        end
    end
    return false
end

local function pushRecent(jobId)
    if not jobId or jobId == "" then
        return
    end

    for i = #RECENT, 1, -1 do
        if RECENT[i] == jobId then
            table.remove(RECENT, i)
        end
    end

    table.insert(RECENT, 1, jobId)

    while #RECENT > RECENT_LIMIT do
        table.remove(RECENT, #RECENT)
    end
end

local function markCurrentServer()
    local currentJobId = game.JobId
    if currentJobId and currentJobId ~= "" then
        VISITED[currentJobId] = true
        pushRecent(currentJobId)
    end
end

local function hasTooManyPlayers(server)
    local players = tonumber(server.playerCount) or 0
    return players > MAX_PLAYERS
end

local function isValidServer(server)
    if not server.jobId then
        return false
    end

    if server.jobId == game.JobId then
        return false
    end

    if VISITED[server.jobId] then
        return false
    end

    if isInRecent(server.jobId) then
        return false
    end

    if hasTooManyPlayers(server) then
        return false
    end

    if isSprout(server) then
        local remaining = getRemainingSeconds(server)

        if remaining <= 0 then
            return false
        end

        if remaining < MIN_SPROUT_SECONDS then
            return false
        end
    end

    return getPriority(server) > 0
end

local function fetchValidated()
    local url = ("https://bss-tools.com/api/workspaces/%s/validated"):format(userId)

    local res = request({
        Url = url,
        Method = "GET",
        Headers = {
            ["secret-key"] = secretKey
        }
    })

    if not res or res.StatusCode ~= 200 then
        warn("API error:", res and res.Body or "no response")
        return {}
    end

    local ok, data = pcall(function()
        return HttpService:JSONDecode(res.Body)
    end)

    if not ok or not data then
        warn("JSON decode error")
        return {}
    end

    return data.results or {}
end

local function isBetterServer(candidate, best)
    if not candidate then
        return false
    end

    if not best then
        return true
    end

    local cp = getPriority(candidate)
    local bp = getPriority(best)

    if cp > bp then
        return true
    elseif cp < bp then
        return false
    end

    if isSprout(candidate) and isSprout(best) then
        local cr = getRemainingSeconds(candidate)
        local br = getRemainingSeconds(best)

        if cr < br then
            return true
        elseif cr > br then
            return false
        end
    end

    if isVicious(candidate) and isVicious(best) then
        local cl = tonumber(candidate.level) or 0
        local bl = tonumber(best.level) or 0

        if cl > bl then
            return true
        elseif cl < bl then
            return false
        end
    end

    local cPlayers = tonumber(candidate.playerCount) or 999
    local bPlayers = tonumber(best.playerCount) or 999

    return cPlayers < bPlayers
end

local function pickBestServer(servers)
    local best = nil

    for _, server in ipairs(servers) do
        if isValidServer(server) then
            if isBetterServer(server, best) then
                best = server
            end
        end
    end

    return best
end

markCurrentServer()

while true do
    task.wait(CHECK_DELAY)

    local joinedAgo = tick() - getgenv().BSS_SERVER_JOIN_TIME
    if joinedAgo < TELEPORT_COOLDOWN then
        print("[JOIN COOLDOWN]", math.ceil(TELEPORT_COOLDOWN - joinedAgo), "sec left")
        continue
    end

    local servers = fetchValidated()
    local best = pickBestServer(servers)

    if best then
        local remaining = getRemainingSeconds(best)

        print("========== SELECTED ==========")
        print("Type:", best.type)
        print("Rarity:", best.rarity)
        print("Field:", best.field)
        print("Players:", best.playerCount)
        print("Gifted:", best.gifted)
        print("Level:", best.level)
        print("Priority:", getPriority(best))
        print("Remaining:", remaining == math.huge and "INF" or remaining)
        print("JobId:", best.jobId)
        print("==============================")

        VISITED[best.jobId] = true
        pushRecent(best.jobId)

        TeleportService:TeleportToPlaceInstance(placeId, best.jobId, LocalPlayer)
        task.wait(3)
    else
        print("[SCAN] Нет подходящих validated серверов")
    end
end
