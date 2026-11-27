// Règles de détection propres à OptiMac.
// Elles reconnaissent un comportement ou une famille par le contenu du fichier, quel que soit son nom.
// OptiMac ne les applique pas aux programmes signés par un éditeur identifié (voir ContentScan.swift).

private rule OM_Programme
{
    condition:
        uint32(0) == 0xfeedface or uint32(0) == 0xfeedfacf or uint32(0) == 0xcefaedfe or
        uint32(0) == 0xcffaedfe or uint32(0) == 0xbebafeca or uint32(0) == 0xcafebabe
}

private rule OM_Script
{
    condition:
        uint16(0) == 0x2123
}

rule OM_Adware_Famille
{
    strings:
        $a1 = "pirrit" nocase
        $a2 = "genieo" nocase
        $a3 = "installmac" nocase
        $a4 = "bundlore" nocase
        $a5 = "shlayer" nocase
        $a6 = "mughthesec" nocase
        $a7 = "crossrider" nocase
        $a8 = "maxofferdeal" nocase
        $a9 = "searchmine" nocase
        $a10 = "operatorsearch" nocase
    condition:
        (OM_Programme or OM_Script) and any of them
}

rule OM_Voleur_MotDePasse
{
    strings:
        $d1 = "dscl" nocase
        $d2 = "authonly" nocase
        $h = "hidden answer" nocase
        $o = "osascript" nocase
    condition:
        (OM_Programme or OM_Script) and all of them
}

rule OM_Voleur_Donnees
{
    strings:
        $h = "hidden answer" nocase
        $o = "osascript" nocase
        $k1 = "login.keychain-db"
        $k2 = "Login Data"
        $k3 = "Cookies.binarycookies"
        $w1 = "nkbihfbeogaeaoehlefnkodbefgpgknn"
        $w2 = "Exodus" nocase
        $w3 = "Electrum" nocase
        $w4 = "wallet" nocase
    condition:
        (OM_Programme or OM_Script) and $h and $o and 1 of ($k*) and 1 of ($w*)
}

rule OM_Lanceur_Cache
{
    strings:
        $b1 = "base64 -d" nocase
        $b2 = "base64 --decode" nocase
        $b3 = "base64 -D"
        $c = "curl " nocase
        $x = "chmod +x" nocase
        $q = "com.apple.quarantine"
    condition:
        OM_Script and 1 of ($b*) and $c and $x and $q
}
