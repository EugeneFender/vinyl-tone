const skins = {
  walnut: ['Орех', 'Деревянный корпус, латунные ручки и клавиша питания.'],
  graphite: ['Графит', 'Тёмный корпус, квадратные клавиши и вертикальные фейдеры.'],
  porcelain: ['Фарфор', 'Светлый глянец, тонкие ползунки и утопленный переключатель.'],
  chrome: ['Хром', 'Шлифованный металл, ребристые колёсики и светлый тонарм.'],
  studio: ['Студия', 'Тёмное студийное оформление с янтарными акцентами.'],
};

const choices = document.querySelector('.choices');
const skinImage = document.querySelector('#skin-image');
const skinCaption = document.querySelector('#skin-caption');

choices.addEventListener('click', (event) => {
  const button = event.target.closest('button[data-skin]');
  if (!button) return;

  const key = button.dataset.skin;
  const [name, description] = skins[key];
  for (const option of choices.querySelectorAll('button')) {
    option.setAttribute('aria-pressed', String(option === button));
  }
  skinImage.src = `assets/${key}.webp`;
  skinImage.alt = `Интерфейс Vinyl Tone в скине «${name}»`;
  skinCaption.textContent = description;
});
choices.hidden = false;

async function updateDownload() {
  try {
    const response = await fetch('https://api.github.com/repos/EugeneFender/vinyl-tone/releases/latest');
    if (!response.ok) return;

    const release = await response.json();
    const tag = release.tag_name;
    if (typeof tag !== 'string' || !/^v\d+\.\d+(\.\d+)?$/.test(tag)) return;

    const filename = `VinylTone-${tag.slice(1)}.dmg`;
    const url = `https://github.com/EugeneFender/vinyl-tone/releases/download/${tag}/${filename}`;
    if (!release.assets?.some((asset) => asset.browser_download_url === url)) return;

    document.querySelector('[data-version]').textContent = tag;
    for (const link of document.querySelectorAll('[data-download]')) link.href = url;
  } catch {
    // The built-in release link remains available when the API is unreachable.
  }
}

updateDownload();
