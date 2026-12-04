local _, addon = ...

-- Optional screenshots are WoW textures in Resources/Media/Presets.
-- Set screenshot to the file name and aspectRatio for images other than 16:9.
addon.Profiles.authoredPresets = {
    {
        name = 'CouchMode Author Layout',
        description = 'The author’s personal mix of CouchMode modules and screen placements.',
        share = table.concat({
            'CouchMode:1:1Dv3VXXvv8D7A3000s8UPXPrjwofInTL2ih38PqrXES9g7O1XoR38H5byUZm3DNj(oZDYDUJD2i(iSnumsT8WcI0WlGw',
            'HajKavT)d0ixe8esx8d8wfi)as8QFaXdvkCo3zMnRdWl23zMZ9C(DoNFNF37M)d6eYi2uFAGm6pUnSUjvmdjsAqed3oKh5j94brNRuZ5',
            'N6MFYNnvUC5kDV5)0)9rnHv5QgY9cKwglvR2sl29UXE2RvZLeSw0WQc6TCNp90x(Pp9PWwEs4BC(taBrnGAqHVxGNpjm1QNm6gOZqh)K',
            'Z8LUqoTvTQT0Yvx4kZxBNemTmFdQabvQNV(V9rpjDp5kAMl1ZPjWIKasF2USHBMTV0r)KmBRgseYMzyWAUpsLyZuF1V90asZRgOtsIvz',
            'UY1SKCOO0lVU6FAIhK6XrKtL4XUjwRbDN4apzzbXNgn8Uzjq)1YJTWx83td3j(Z)(hKaPxPnJZLv5mggOXbagqzAZVXVlxA8M6YfFZrH',
            'sQAadexvTionOABCg)Va28cOnoFZPWLywMg95PeM0TVAI5lE1)wsNbAMpiRMyi9cZsYNCLdvoTTmvUIV93shu1HmSDjYetYx6EqvsaDk',
            'ekTIOsPxqJOnl1YNkaZcKNZYL61Wvo7OcAaXIrDmRUHNJ09HJjAqdOccByJ68azhdQfj6exJgtnSinIQRoUPrz4dJBCnOkk8cCH)inwX',
            '7(0J26ME0nQ1mKo4oleSoWC5IM6I9nfZWzX(br1TQsVBL1zu1xzGxR1mejTbyZ1REtclM(5glyZdM2ybgyqRS(Y4LwD2rlD7zhTZcsQ)',
            '8AyFX2RWfYYEuMZ4g4Ycv1pCa1yO5hR0TF4yHfni2R1qWJdCwkKy7jBU8atCQZF22gWKGgwLvtmU60dQMCFQtLgM3s9M1vVfaVhwu92x',
            'x91(C17mT6DP95x1(28D26(8aAn69KyAFKUsoNzreZYTxBsjpS3xX6K6KTZEC1ljS4chQy6cwmWwOOh(6BWfmNfjHR4Y3yABP360Rhtb',
            'gTPre47boiuV3nZbZL0QC3bgVRqSOSOPzHUK00kZQBNpSypdqiO7nLAwbOfvYNcHRuON9vF2YPlunYLesBlO2ssqdOpnG6L69zJcHhPF',
            '8ElCDkC3oXVPq0mnmvleoKpFDQgNzWpSup4HEPkrqJmdl1VNRjiRtzM9I8vkeo8E20YuznK)98BCwkBD0B716AckjkwhMHYSEgGFsfyp',
            '4q7X208PfWC24BW5(7BVbyoKxN(zSWceTH6T)Nl7H61RThWfh0GcknMvjy9OqBTtWcUQC7ELPLlmXPEpJ7dHEW9spQWTjSvGHkpirAzd',
            '6EvHX6npCyrIusSDRXXrsqxrsDBhHPThuHmnUhmkLx)IvaP11CBHlXrnZUj4ego5IYLifkzLVuJ8Le5vFD3WIbzERkf(lWmNeuuuxAGx',
            'sDC3WH691vxQEDqIjFFV62PVQncY96Dm7otjb(VlSDcMOmgc8m0CluhAFDRJtORifejXAX5MDHBS42Xr0zyKOiThD7G72qVfxJMqoY2)',
            'U9qW0b2UCHAWTq5oqTUpquibeNdtZduUAeuuPjJqQrg4O48g2wKUZ6HtbGc0xoou9Q)v4dDQ7XaoZvJdwZSLp5EOGu0OwrnJGfMQrE4W',
            'v9WxbnNybiSA30SJGggljOBmR6dS5MMTQNotos76ehkWyjnhv)YYWb(QtUnrldKQzvqvCyi0Qd)VGQ(UykFlxAW14YYXmMPYkVYxfOlK',
            '1CbcUlN58OWHWNxkG1CHGz4(wePRAK)WRQo2yDSX6auTSLj0aC4YTfjwYN3ZH6c9D1Dz7xXDBbcA9v0Wk2KjfUlK09MSlEGJrSfW4J28',
            '176h1itSzmLuB4w0agbopzvOddkea8wZliDhMcUMJC78qjAD4uqejMDJKnzuJM4HiMg(ChAR6egiUAVgue2bBV6G4sC4ByUDwmtESBIJ',
            'acf1z1TYSnPO2gBmAM1ShEBBgXpSgFfBbLgyUtQxwkwY8GJ(w6g1QSW1MRNdWm6DdlMMlR4HYIvadn3kDJ7LGxOKOW2z7954(dcSSjMe',
            'QFWIloXK7MzwAOvFCArz1pmFw9eHF35moXviW8apWjSKJxeQYuJWGQzd4ceoMQH)zq5j8qe2gKMAvSf8dHJfHt6rAzrn)yUaQFZRfAJI',
            'G4ZLbDKahM(vUHh)z7vRaUK1DOAEyn4MhMT10tgCba1hRgf4Or6sEMEN6L)ha7u16siF8hUNXSZGJzafvta)(Uahu9dCvFqct7lEzGPP',
            'EF3TVBmHbK9LQxXRoDy1loos5)EQtQoYMhr9JEdLSqx8K8WB5faHTPkwD(DtNSFwpU)3OpZt9DVeoodtQvGezrAuePbn6a7efsTNlq4z',
            '7IxV2u9twv9tHCY1lcVXsYvmg4OHfTE(lqKxnYSJQE8yD9t81YqCrPJ37SDT5(GnYfbkRBxCUoR2yLiAm50vQO(it1Vq9lvpOqNEcvr)',
            'Amv)oNw1XmC00w7k86WPBaztM0JYMItKoW2qsxae(710wwFDYilaMWXdBZTTzXouh9jk53Tp7WlxBQ(nMQxyZHWqt0Iir)xAJDrosfaH',
            'OmMAntLnqL(vhSZZCLRUVcD)JDAD38dFff3uDN)Ns9QdUoeSwzeE1j7e5d3PgV5lOm0Bulrl(0NAYZQv3tskZoj3vUmuvrTWDQZ8ct(K',
            'E7Q9NW(EuFSpSRmXzama))mxegj))Ybtq977AGGqmlTojMjvY5V8)8XpwF))Jn)u)4C5WFJKfetESCsFITAK5N6rd9ZXFIHvDgzDUquN',
            'J6pI)Zp',
        }),
    },
}
