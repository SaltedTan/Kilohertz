-- Only Music's public scripting interface. No UI scripting or library edits.
on snapshot()
    tell application id "com.apple.Music"
        set playback to player state as text
        set trackKey to "-"
        set listKey to "-"
        set hz to 0
        set positionSeconds to 0
        try
            set trackKey to persistent ID of current track
            set positionSeconds to player position
            set hz to sample rate of current track
            if hz is missing value then set hz to 0
        end try
        try
            set listKey to persistent ID of current playlist
            -- Playing a song from Library returns it in the Music collection.
            if class of current playlist is library playlist then set listKey to persistent ID of (first user playlist whose special kind is Music)
        end try
        return playback & tab & trackKey & tab & hz & tab & positionSeconds & tab & (mute as text) & tab & (sound volume as text) & tab & listKey
    end tell
end snapshot

on originalTrack(trackKey, listKey)
    tell application id "com.apple.Music"
        if listKey is not "-" then
            set originalList to first playlist whose persistent ID is listKey
            return first track of originalList whose persistent ID is trackKey
        end if
        return first track of library playlist 1 whose persistent ID is trackKey
    end tell
end originalTrack

on pauseAndWait()
    tell application id "com.apple.Music"
        -- A buffered selection can start after Music has accepted pause.
        pause
        repeat 20 times
            delay 0.15
            if player state is paused then
                delay 0.15
                if player state is paused then return
            end if
            if player state is playing then pause
        end repeat
        if player state is stopped then return
        error "Could not pause Music. Leaving it silent."
    end tell
end pauseAndWait

on run args
    if application id "com.apple.Music" is not running then error "Open Music first."
    set action to item 1 of args
    with timeout of 8 seconds
        tell application id "com.apple.Music"
            if action is "state" then return my snapshot()
            if action is "fixture" then
                if shuffle enabled or song repeat is one then error "Turn off shuffle and repeat-one for the test."
                set listName to item 2 of args
                set n to item 3 of args as integer
                set firstIndex to item 4 of args as integer
                set matches to every user playlist whose name is listName
                if (count matches) is not 1 then error "Expected exactly one matching test playlist."
                set testList to item 1 of matches
                if (count tracks of testList) < firstIndex + n - 1 then error "The playlist is shorter than the configured sequence."
                set resultText to persistent ID of testList
                repeat with i from firstIndex to (firstIndex + n - 1)
                    set t to track i of testList
                    if duration of t < 10 then error "Test tracks must be at least ten seconds long."
                    set resultText to resultText & tab & (persistent ID of t)
                end repeat
                return resultText
            end if
            if action is "can-restore" then
                set saved to my originalTrack(item 2 of args, item 3 of args)
                return persistent ID of saved
            end if
            if action is "mute" then
                -- Music can report mute=false even at zero volume. Change only
                -- the app's volume, never the system speaker volume.
                if not mute then set sound volume to 0
                if not mute and sound volume is not 0 then error "Music could not be silenced."
                return "ok"
            end if
            if action is "finish" then
                my pauseAndWait()
                -- Still restore volume if the stream vanished or a seek fails.
                -- The runner checks the final song and position separately.
                try
                    if (persistent ID of current track) is (item 2 of args) then set player position to (item 3 of args as real)
                end try
                if sound volume is not (item 4 of args as integer) then set sound volume to (item 4 of args as integer)
                if mute is not ((item 5 of args) is "true") then set mute to ((item 5 of args) is "true")
                return "ok"
            end if
            if not mute and sound volume is not 0 then error "Music is no longer silent."
            if action is "restore" then
                set saved to my originalTrack(item 2 of args, item 3 of args)
                play saved
            else if action is "recover" then
                stop
                set saved to my originalTrack(item 2 of args, item 3 of args)
                play saved with once
                delay 0.25
                my pauseAndWait()
            else if action is "start" or action is "burst" then
                set listKey to item 2 of args
                set testList to first user playlist whose persistent ID is listKey
                set targetTrack to track (item 3 of args as integer) of testList
                if persistent ID of targetTrack is not (item 4 of args) then error "The test playlist changed."
                if action is "burst" then
                    next track
                    delay 0.18
                    play targetTrack
                    delay 0.12
                    my pauseAndWait()
                else if (item 3 of args) is "1" then
                    -- Playing an individual track can leave the prior queue next.
                    play testList
                else
                    play targetTrack
                end if
            else if action is "seek" then
                if player state is not playing or persistent ID of current track is not (item 2 of args) then error "Track changed before seek."
                set player position to ((duration of current track) - 3)
            else if action is "resume" then
                if player state is playing then error "The pause did not take effect."
                play
            else
                error "Unknown test action."
            end if
            return "ok"
        end tell
    end timeout
end run
