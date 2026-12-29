/// 앱 화면에 보여 줄 고지. README와 내용을 맞춘다.
public enum Notices {
    /// 한컴 공개 문서의 사용 조건이라 문장을 바꾸지 않는다.
    public static let hancom = "본 제품은 한글과컴퓨터의 한/글 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다."
    /// 규약. README 두 개의 맨 앞에도 같은 문장이 있어야 한다. 바꾸려면 AGENTS.md부터 본다.
    public static var promises: [String] { [
        L("한 번 놓으면 끝나요. 결과는 언제나 새 파일로 원본 옆에 남아요. 그 폴더에 쓸 수 없으면 ~/FileDunk/results에 남아요."),
        L("결과의 이름, 형식, 구성은 정해져 있어요. AI가 구성을 빠뜨리면 알려 드려요."),
        L("원본은 고치거나 덮어쓰지 않아요."),
        L("AI는 놓은 파일의 사본만 읽어요. 고른 에이전트를 못 쓰면 다른 곳으로 보내지 않고 멈춰요."),
    ] }
    public static var license: String { L("MIT 라이선스의 무료 오픈소스예요. 저작권 표시와 라이선스 문구만 남기면 누구나 쓰고, 고치고, 배포할 수 있어요.") }
    public static var warranty: String { L("아무 보증 없이 제공돼요. AI가 만든 결과와 비밀값 가리기는 틀리거나 빠뜨릴 수 있으니 쓰기 전에 확인해 주세요.") }
    public static var affiliation: String { L("FileDunk는 Anthropic, Google, Ollama, 한글과컴퓨터 등이 만들거나 보증한 제품이 아니에요. 제품 이름은 각 회사의 상표예요.") }
    public static var dataFlow: [(name: String, text: String)] { [
        ("Claude, Antigravity", L("놓은 파일과 지시문이 각각 Anthropic과 Google로 전송돼요. 보관과 학습 여부는 그 도구의 계정 설정과 약관을 따라요.")),
        ("Ollama", L("이 컴퓨터 안의 Ollama로만 보내요.")),
        (L("비밀값 가리기"), L("AI 없이 이 컴퓨터 안에서만 처리해요.")),
        ("FileDunk", L("파일이나 사용 기록을 모으지 않아요. 작업용 임시 사본은 끝나면 지워요.")),
    ] }
}
