import QuillCore

/// Worked examples for each rewrite style. They steer a small model better than instructions,
/// but only when they match the text: same language and, in French, same "tu" or "vous".
/// Measure on a scored set before changing them.
enum RewriteExamples {
    static func pairs(for style: RewriteStyle, text: String, language: String?) -> [(String, String)] {
        guard language == "fr" else { return Array(zip(englishSources, english(style))) }
        let all = Array(zip(frenchSources, french(style)))
        // Casual, short question, message to a colleague ("tu"); letter, short question, message ("vous").
        return switch RewriteHints.address(in: text) {
        case .tu: Array(all[0...2])
        case .vous: Array(all[3...5])
        case nil: [all[0], all[4], all[5]]
        }
    }

    // MARK: - English

    private static let englishSources = [
        "hi so i was kinda thinking the CSV export is maybe broken since few days?? like 10 customers complained, could someone maybe look before thursday",
        "do you have the login for staging",
        """
        Hello Sam,

        I am getting in touch because of the fact that the contract has still not been signed, and we would need it before the 15th in order to be able to start.

        Could you please let me know if there is anything that is blocking on your side?
        """
    ]

    private static func english(_ style: RewriteStyle) -> [String] {
        switch style {
        case .improve: [
            "Hi, I think the CSV export has been broken for a few days, and about 10 customers have complained. Could someone look into it before Thursday?",
            "Do you have the login for staging?",
            "Hello Sam,\n\nThe contract still hasn't been signed, and we need it before the 15th to get started.\n\nIs anything blocking on your side?"
        ]
        case .shorten: [
            "CSV export broken for days, 10 complaints. Can someone look before Thursday?",
            "Got the staging login?",
            "Hello Sam,\n\nWe need the signed contract before the 15th to start. Anything blocking?"
        ]
        case .formal: [
            "Hello, the CSV export appears to have been failing for several days, and approximately 10 customers have reported the issue. Could someone please investigate before Thursday?",
            "Could you please share the login for staging?",
            "Dear Sam,\n\nI am writing regarding the contract, which has not yet been signed. We require it before the 15th in order to begin.\n\nCould you please inform me of any obstacle on your side?"
        ]
        case .friendly: [
            "Hi everyone! It looks like the CSV export has been acting up for a few days, and about 10 customers have let us know. Could someone take a look before Thursday? Thanks so much!",
            "Hey! Do you happen to have the login for staging? Thanks!",
            "Hi Sam,\n\nI hope you're doing well! We're still missing the signed contract, and we'd love to have it before the 15th so we can get started.\n\nIs there anything I can help with on your side?\n\nThanks a lot!"
        ]
        case .confident: [
            "Hi, the CSV export has been broken for days and 10 customers have complained. Who can fix it before Thursday?",
            "Can you send me the login for staging?",
            "Hello Sam,\n\nThe contract is still not signed. We need it before the 15th to start.\n\nWhat is blocking on your side?"
        ]
        case .simplify: [
            "Hi, the CSV export does not work. It broke a few days ago. About 10 customers told us. Can someone look at it before Thursday?",
            "Do you have the login for staging?",
            "Hello Sam,\n\nThe contract is not signed yet. We need it before the 15th to start.\n\nIs there a problem on your side?"
        ]
        }
    }

    // MARK: - French

    private static let frenchSources = [
        "yo, tu pourrais regarder pourquoi l'export CSV plante ? 10 clients se sont plaint, faudrait que ce soit réglé avant jeudi si t'as le temps",
        "t'as le mot de passe du wifi",
        """
        Salut Karim,

        merci pour ton retour. je trouve que ton idée est bonne mais je pense qu'il faudrait quand même en parler avec Nadia avant lundi, tu veux que je lui écrive ?
        """,
        """
        Bonjour Monsieur Petit,

        Je me permets de vous signaler que l'ascenseur est de nouveau en panne depuis lundi, et que plusieurs voisins âgés ne peuvent plus sortir de chez eux.

        Est-ce que vous pourriez demander au technicien de passer cette semaine ?
        """,
        "vous savez si le parking est ouvert le samedi",
        "Bonjour, est-ce que vous seriez disponible la semaine prochaine pour faire un point sur le projet, moi je suis libre mardi et jeudi après-midi mais sinon on peut aussi faire ça par téléphone"
    ]

    private static func french(_ style: RewriteStyle) -> [String] {
        switch style {
        case .improve: [
            "Salut, tu pourrais regarder pourquoi l'export CSV plante ? 10 clients se sont plaints, et il faudrait que ce soit réglé avant jeudi, si tu as le temps.",
            "Tu as le mot de passe du wifi ?",
            "Salut Karim,\n\nMerci pour ton retour. Ton idée est bonne, mais il faudrait en parler avec Nadia avant lundi. Tu veux que je lui écrive ?",
            "Bonjour Monsieur Petit,\n\nL'ascenseur est de nouveau en panne depuis lundi, et plusieurs voisins âgés ne peuvent plus sortir de chez eux.\n\nPourriez-vous demander au technicien de passer cette semaine ?",
            "Savez-vous si le parking est ouvert le samedi ?",
            "Bonjour, seriez-vous disponible la semaine prochaine pour faire un point sur le projet ? Je suis libre mardi et jeudi après-midi, mais nous pouvons aussi nous appeler."
        ]
        case .shorten: [
            "L'export CSV plante, 10 plaintes. Tu peux regarder avant jeudi ?",
            "T'as le code wifi ?",
            "Salut Karim,\n\nMerci ! Bonne idée, mais parlons-en à Nadia avant lundi. Je lui écris ?",
            "Bonjour Monsieur Petit,\n\nL'ascenseur est en panne depuis lundi et bloque des voisins âgés. Le technicien peut-il passer cette semaine ?",
            "Le parking est-il ouvert le samedi ?",
            "Bonjour, un point sur le projet la semaine prochaine ? Je suis libre mardi et jeudi après-midi, ou par téléphone."
        ]
        case .formal: [
            "Bonjour, pourriez-vous examiner la raison pour laquelle l'export CSV ne fonctionne plus ? 10 clients nous ont signalé le problème, et il serait souhaitable de le résoudre avant jeudi, si votre emploi du temps le permet.",
            "Pourriez-vous me communiquer le mot de passe du wifi ?",
            "Bonjour Karim,\n\nJe vous remercie pour votre retour. Votre idée me paraît pertinente ; il conviendrait toutefois d'en discuter avec Nadia avant lundi. Souhaitez-vous que je lui écrive ?",
            "Monsieur Petit,\n\nJe souhaite vous signaler que l'ascenseur est de nouveau hors service depuis lundi. Plusieurs voisins âgés se trouvent ainsi dans l'impossibilité de quitter leur domicile.\n\nPourriez-vous solliciter l'intervention du technicien dans le courant de la semaine ?",
            "Pourriez-vous m'indiquer si le parking est ouvert le samedi ?",
            "Bonjour, je souhaiterais convenir d'un rendez-vous la semaine prochaine afin de faire le point sur le projet. Je suis disponible mardi et jeudi après-midi. À défaut, un entretien téléphonique me conviendrait également."
        ]
        case .friendly: [
            "Salut ! Est-ce que tu pourrais jeter un œil à l'export CSV ? Il plante, et 10 clients nous l'ont signalé. Si tu as le temps avant jeudi, ce serait top. Merci beaucoup !",
            "Coucou ! Tu aurais le mot de passe du wifi, s'il te plaît ? Merci !",
            "Salut Karim !\n\nMerci beaucoup pour ton retour. J'aime bien ton idée ! Ce serait bien d'en parler avec Nadia avant lundi. Tu veux que je lui écrive ?",
            "Bonjour Monsieur Petit,\n\nJ'espère que vous allez bien ! L'ascenseur est malheureusement encore en panne depuis lundi, et plusieurs voisins âgés ne peuvent plus sortir de chez eux.\n\nPourriez-vous demander au technicien de passer cette semaine ? Merci beaucoup !",
            "Bonjour ! Sauriez-vous si le parking est ouvert le samedi ? Merci !",
            "Bonjour ! Est-ce que vous auriez un moment la semaine prochaine pour faire un point sur le projet ? Je suis libre mardi et jeudi après-midi, et on peut aussi s'appeler si c'est plus simple pour vous. Merci !"
        ]
        case .confident: [
            "Salut, l'export CSV plante et 10 clients se sont plaints. Il faut le régler avant jeudi. Tu peux t'en occuper ?",
            "Tu peux me donner le mot de passe du wifi ?",
            "Salut Karim,\n\nMerci pour ton retour. Ton idée est bonne. Il faut en parler avec Nadia avant lundi. Je lui écris ?",
            "Bonjour Monsieur Petit,\n\nL'ascenseur est de nouveau en panne depuis lundi. Des voisins âgés ne peuvent plus sortir de chez eux.\n\nLe technicien doit passer cette semaine. Quand peut-il venir ?",
            "Le parking est-il ouvert le samedi ?",
            "Bonjour, faisons un point sur le projet la semaine prochaine. Je suis libre mardi et jeudi après-midi, ou par téléphone. Quel créneau vous convient ?"
        ]
        case .simplify: [
            "Salut, l'export CSV ne marche plus. 10 clients se sont plaints. Tu peux regarder avant jeudi, si tu as le temps ?",
            "Tu as le mot de passe du wifi ?",
            "Salut Karim,\n\nMerci pour ton retour. Ton idée est bonne. Il faut en parler avec Nadia avant lundi. Tu veux que je lui écrive ?",
            "Bonjour Monsieur Petit,\n\nL'ascenseur est encore en panne depuis lundi. Des voisins âgés ne peuvent plus sortir.\n\nPouvez-vous demander au technicien de venir cette semaine ?",
            "Est-ce que le parking est ouvert le samedi ?",
            "Bonjour, êtes-vous libre la semaine prochaine pour parler du projet ? Je suis libre mardi et jeudi après-midi. On peut aussi se téléphoner."
        ]
        }
    }
}
