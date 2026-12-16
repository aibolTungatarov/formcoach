import FormEngine


/// Safety wording of the built-in answers. The model's own rules are in server/src/prompts.ts.
enum CoachSafety {
    static var painAnswer: String {
        localized(ru: """
        Прекрати упражнение и не тренируйся через боль. Я не могу определить её причину и не даю \
        медицинских советов — обратись к врачу, прежде чем возвращаться к тренировкам.

        Если боль сильная, возникла в груди или трудно дышать, сразу звони в скорую помощь.
        """, en: """
        Stop the exercise and don't train through pain. I can't tell what is causing it and I don't give \
        medical advice. See a doctor before you go back to training.

        If the pain is severe, is in your chest, or it is hard to breathe, call emergency services right away.
        """)
    }

    static var planNote: String {
        localized(ru: "При боли или плохом самочувствии остановись и обратись к врачу.", en: "If you feel pain or unwell, stop and see a doctor.")
    }
}
