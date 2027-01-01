' Preferências, escolha de áudio e legenda, leitura de legendas e avisos de conteúdo.
sub main()
    reset()
    storeWrite("prefs", {})
    check("padrão", [pref("audio1"), pref("forced"), pref("skipIntro"), pref("still")], ["", true, false, "4"])
    setPref("skipIntro", true)
    setPref("audio1", "por")
    check("guarda o que mudou", [pref("skipIntro"), pref("audio1"), storeRead("prefs", {}).count()], [true, "por", 2])
    setPref("skipIntro", false)
    check("voltar ao padrão apaga", storeRead("prefs", {}).count(), 1)
    for each page in ["legendas", "player", "aovivo"]
        for each part in prefPage(page).groups
            for each item in part.items
                if item.action = invalid then check("item conhecido: " + item.key, prefDefaults()[item.key] <> invalid, true)
                check("texto do valor: " + item.key, choiceName(item) <> "", true)
            end for
        end for
    end for
    storeWrite("prefs", {})

    check("códigos de idioma", [langKey("pt-BR"), langKey("pob"), langKey("en-US"), langKey("deu"), langKey(""), langKey("und")], ["por", "por", "eng", "ger", "", "und"])

    audio = [{ Track: "1", Language: "en", Name: "Director's Commentary" }, { Track: "2", Language: "por", Name: "Dublado" }, { Track: "3", Language: "eng", Name: "English 5.1" }]
    check("áudio preferido", trackOf(chooseAudio(audio, "por", "", "por")), "2")
    check("comentário não conta", trackOf(chooseAudio(audio, "eng", "", "por")), "3")
    check("original não é a dublagem", trackOf(chooseAudio(audio, "original", "", "por")), "3")
    check("segunda opção", trackOf(chooseAudio(audio, "jpn", "por", "por")), "2")
    check("sem preferência não mexe", trackOf(chooseAudio(audio, "", "", "por")), "")
    check("título no idioma do app", trackOf(chooseAudio([{ Track: "9", Language: "por", Name: "" }], "original", "", "por")), "")

    captions = [{ TrackName: "a", Language: "por", Description: "Forced" }, { TrackName: "b", Language: "eng", Description: "" }, { TrackName: "c", Language: "por", Description: "Brasil - Addon" }]
    check("legenda completa com áudio estrangeiro", chooseCaption(captions, "por", "", true, "eng").track.TrackName, "c")
    check("só a forçada com áudio próprio", chooseCaption(captions, "por", "", true, "pt-BR").track.TrackName, "a")
    check("sem a opção, completa", chooseCaption(captions, "por", "", false, "por").track.TrackName, "c")
    check("áudio próprio sem forçada desliga", chooseCaption([captions[1]], "por", "eng", true, "por"), { off: true })
    check("segunda legenda", chooseCaption([captions[1]], "por", "eng", true, "jpn").track.TrackName, "b")
    check("sem legenda", chooseCaption(captions, "off", "", true, "eng"), { off: true })
    check("como estiver", chooseCaption(captions, "", "eng", true, "eng"), {})

    check("idiomas dos addons", captionLanguages(), ["por", "eng", "spa"])
    setPref("sub1", "ger")
    check("o preferido vem antes", captionLanguages(), ["ger", "por", "eng", "spa"])
    storeWrite("prefs", {})

    nl = Chr(13) + Chr(10)
    srt = "1" + nl + "00:00:02,500 --> 00:00:04,000" + nl + "<i>Oi</i>" + nl + "{\an8}tudo &amp; bem?" + nl + nl + "2" + nl + "00:01:00,000 --> 00:01:01,000" + nl + "Tchau" + nl
    cues = readCues(srt)
    check("falas do srt", [cues.count(), cues[0].t, cues[1].t], [2, "Oi" + Chr(10) + "tudo & bem?", "Tchau"])
    check("tempos", [cues[0].a, cues[0].b, cues[1].a], [2.5, 4, 60])
    vtt = readCues("WEBVTT" + Chr(10) + Chr(10) + "00:05.000 --> 00:06.500 align:center" + Chr(10) + "Vtt" + Chr(10) + Chr(10) + "NOTE nada" + Chr(10))
    check("vtt", vtt, [{ a: 5.0, b: 6.5, t: "Vtt" }])
    check("sem falas", readCues("<html>erro</html>").count(), 0)
    check("fala do momento", [cueAt(cues, 3, 0), cueAt(cues, 30, 0), cueAt(cues, 90, 1), cueAt(cues, 2, 1)], [0, 1, 2, 0])

    latin = CreateObject("roByteArray")
    latin.FromHexString("4EE36F2085")
    check("legenda em Windows-1252", readable(latin), "Não …")
    utf = CreateObject("roByteArray")
    utf.FromAsciiString("Não")
    check("legenda em UTF-8", readable(utf), "Não")
    check("texto do atraso", [delayText(0), delayText(1.5), delayText(-0.5)], ["No tempo do arquivo", "1,5 s depois", "0,5 s antes"])

    guide = { parentsGuide: [
        { category: "VIOLENCE", severityBreakdowns: [{ severityLevel: "moderate", voteCount: 9 }, { severityLevel: "none", voteCount: 2 }] }
        { category: "PROFANITY", severityBreakdowns: [{ severityLevel: "none", voteCount: 9 }] }
        { category: "ALCOHOL_DRUGS", severityBreakdowns: [{ severityLevel: "severe", voteCount: 9 }] }
    ] }
    check("motivos, os fortes antes", reasonsFrom(guide), "álcool e drogas, violência")
    check("idade do país", ageFrom({ certificates: [{ rating: "PG-13", country: { code: "US" } }, { rating: "14", country: { code: "BR" } }] }, ""), "14")
    check("idade do addon", ageFrom(invalid, "12"), "12")
    print "fim"
end sub

function trackOf(track as dynamic) as string
    if track = invalid then return ""
    return track.Track
end function
