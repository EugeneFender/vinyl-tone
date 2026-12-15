import { translations } from './languages.js?v=11';

const languageSelect = document.querySelector('#language');
const defaultTitle = document.title;
const languageKey = 'vinyl-tone-language';
const translatedFields = [
  ['data-i18n', null],
  ['data-i18n-alt', 'alt'],
  ['data-i18n-aria-label', 'aria-label'],
  ['data-i18n-content', 'content'],
].flatMap(([marker, attribute]) => [...document.querySelectorAll(`[${marker}]`)].map((element) => ({
  element,
  attribute,
  key: element.getAttribute(marker),
  fallback: attribute ? element.getAttribute(attribute) : element.textContent,
})));

let locale = 'ru';

function preferredLanguage() {
  const explicit = new URLSearchParams(window.location.search).get('lang');
  if (Object.hasOwn(translations, explicit)) return explicit;

  try {
    const saved = localStorage.getItem(languageKey);
    if (Object.hasOwn(translations, saved)) return saved;
  } catch {
    // The URL and browser preferences work without local storage.
  }

  for (const preference of navigator.languages) {
    const [language, ...subtags] = preference.toLowerCase().split('-');
    if (['ru', 'en', 'es'].includes(language)) return language;
    if (language === 'zh' && !subtags.some((tag) => ['hant', 'tw', 'hk', 'mo'].includes(tag))) {
      return 'zh-Hans';
    }
  }
  return 'ru';
}

function renderLanguage(language) {
  locale = language;
  document.querySelector('#copy-result').textContent = '';
  const strings = translations[locale];
  document.documentElement.lang = locale;
  document.title = strings.pageTitle ?? defaultTitle;
  languageSelect.value = locale;

  for (const { element, attribute, key, fallback } of translatedFields) {
    const value = strings[key] ?? fallback;
    if (attribute) {
      element.setAttribute(attribute, value);
    } else {
      element.textContent = value;
    }
  }

  document.querySelector('.home').href = `./?lang=${locale}`;
}

languageSelect.addEventListener('change', () => {
  renderLanguage(languageSelect.value);
  const url = new URL(window.location.href);
  url.searchParams.set('lang', locale);
  history.replaceState(null, '', url);
  try {
    localStorage.setItem(languageKey, locale);
  } catch {
    // The selected language remains shareable in the URL.
  }
});

renderLanguage(preferredLanguage());
languageSelect.closest('label').hidden = false;

async function updateDownload() {
  try {
    const response = await fetch('https://api.github.com/repos/EugeneFender/vinyl-tone/releases/latest');
    if (!response.ok) return;

    const release = await response.json();
    const tag = release.tag_name;
    if (release.draft || release.prerelease || typeof tag !== 'string' || !/^v\d+\.\d+(\.\d+)?$/.test(tag)) return;

    const versionLabel = document.querySelector('[data-version]');
    if (tag.localeCompare(versionLabel.textContent, 'en', { numeric: true }) < 0) return;

    const filename = `VinylTone-${tag.slice(1)}.dmg`;
    const url = `https://github.com/EugeneFender/vinyl-tone/releases/download/${tag}/${filename}`;
    if (!release.assets?.some((asset) => asset.state === 'uploaded' && asset.browser_download_url === url)) return;

    versionLabel.textContent = tag;
    for (const link of document.querySelectorAll('[data-download]')) link.href = url;
  } catch {
    // The versioned DMG link still works when the API is unavailable.
  }
}

updateDownload();

const views = document.querySelector('.views');
const viewButtons = views.querySelectorAll('button');
for (const button of viewButtons) {
  button.addEventListener('click', () => {
    for (const choice of viewButtons) {
      choice.setAttribute('aria-pressed', String(choice === button));
      document.getElementById(choice.getAttribute('aria-controls')).hidden = choice !== button;
    }
  });
}
views.hidden = false;

const command = document.querySelector('#install-command');
const copy = document.querySelector('#copy-command');
const result = document.querySelector('#copy-result');
let feedbackTimer;
copy.hidden = false;
copy.addEventListener('click', async () => {
  clearTimeout(feedbackTimer);
  try {
    await navigator.clipboard.writeText(command.textContent);
    result.textContent = translations[locale].copied;
  } catch {
    const range = document.createRange();
    range.selectNodeContents(command);
    const selection = window.getSelection();
    selection.removeAllRanges();
    selection.addRange(range);
    result.textContent = translations[locale].copyManual;
  }
  feedbackTimer = setTimeout(() => { result.textContent = ''; }, 4500);
});
