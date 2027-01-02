// Keep the release link and both store URLs usable without JavaScript.
const copyButton = document.querySelector(".source-actions button");
const sourceLink = document.querySelector('.source-actions a[href$="/source.json"]');
const statusLine = document.querySelector(".copy-status");
const defaultLabel = copyButton.textContent.trim();
let resetTimer;
copyButton.hidden = false;
copyButton.addEventListener("click", async () => {
  clearTimeout(resetTimer);
  try {
    await navigator.clipboard.writeText(sourceLink.href);
    copyButton.textContent = "Copied!";
    statusLine.textContent = "Source URL copied to clipboard.";
    resetTimer = setTimeout(() => {
      copyButton.textContent = defaultLabel;
      statusLine.textContent = "";
    }, 2500);
  } catch {
    copyButton.textContent = defaultLabel;
    statusLine.textContent = "Copy unavailable here. Open the source JSON to copy its address.";
    sourceLink.focus();
  }
});

// The English HTML is the fallback for the release-specific labels.
const translations = {
  de: ["Zwei Titel überblenden, eine Pause einfügen oder den ersten Titel zu Ende spielen.", "Datenschutz", "Build-Nr."],
  es: ["Encadena dos canciones con un fundido, añade una pausa o deja que termine la primera.", "Privacidad", "Compilación"],
  fr: ["Enchaînez deux titres avec un fondu, ajoutez une pause ou laissez le premier se terminer.", "Confidentialité", "Version de compilation"],
  he: ["אפשר לשלב שני שירים במעבר הדרגתי, להוסיף הפסקה שקטה או לתת לשיר הראשון להסתיים.", "פרטיות", "גרסת בנייה"],
  hi: ["दो गानों के बीच क्रॉसफ़ेड लगाएँ, थोड़ा विराम दें या पहले गाने को पूरा बजने दें।", "गोपनीयता", "बिल्ड"],
  id: ["Padukan dua lagu dengan transisi silang, beri jeda hening, atau biarkan lagu pertama selesai.", "Privasi", "Nomor build"],
  it: ["Sfuma due brani, inserisci una pausa o lascia finire il primo brano.", "Privacy dei dati", "Numero build"],
  ja: ["2曲をクロスフェードでつなぐ、無音の間隔を入れる、前の曲を最後まで再生するなど、曲の切り替え方を選べます。", "プライバシー", "ビルド"],
  ko: ["두 곡을 크로스페이드로 잇거나, 곡 사이에 무음을 넣거나, 앞 곡을 끝까지 들을 수 있어요.", "개인정보 보호", "빌드"],
  pl: ["Przenikaj utwory, dodaj chwilę ciszy lub odtwórz pierwszy utwór do końca.", "Prywatność", "Kompilacja"],
  "pt-BR": ["Faça uma transição suave entre duas músicas, insira uma pausa ou ouça a primeira até o fim.", "Privacidade", "Compilação"],
  ru: ["Добавьте плавный переход или паузу между треками либо дослушайте первый трек до конца.", "Конфиденциальность", "Сборка"],
  th: ["เล่นสองเพลงแบบครอสเฟด เว้นช่วงเงียบ หรือเล่นเพลงแรกจนจบ", "ความเป็นส่วนตัว", "บิลด์"],
  tr: ["İki şarkı arasında çapraz geçiş yapın, sessiz bir ara ekleyin veya ilk şarkıyı sonuna kadar dinleyin.", "Gizlilik", "Derleme"],
  vi: ["Chuyển tiếp mượt mà giữa hai bài hát, chèn khoảng lặng hoặc phát hết bài đầu tiên.", "Quyền riêng tư", "Bản dựng"],
  "zh-Hans": ["选择交叉淡化、在两首歌之间留出静音间隔，或让前一首歌完整播放。", "隐私", "构建版本"],
  "zh-Hant": ["選擇交叉淡化、在兩首歌之間加入靜音間隔，或讓上一首歌完整播放。", "隱私權", "建置版本"],
  "zh-HK": ["選擇交叉淡化、在兩首歌之間加入靜音間隔，或讓上一首歌播至結束。", "私隱", "編譯版本"],
};
const locale = new Intl.Locale(navigator.language);
let key = locale.language;
if (key === "zh") key = locale.region === "HK" ? "zh-HK" : "zh-" + locale.maximize().script;
if (key === "pt" && locale.region === "BR") key = "pt-BR";
if (translations[key]) {
  ["transition-copy", "privacy-link", "build-label"].forEach((id, i) => {
    const node = document.getElementById(id);
    node.lang = key;
    node.dir = "auto";
    node.textContent = translations[key][i];
  });
}
