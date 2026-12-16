const noticeTools = document.querySelector('#notice-tools');
const notices = Array.from(document.querySelectorAll('#notice-list .notice'));
const search = document.querySelector('#notice-search');
const category = document.querySelector('#notice-category');
const theme = document.querySelector('#portal-theme');

function updateThemeButton() {
    theme.textContent = document.documentElement.dataset.theme === 'dark' ? '浅色模式' : '深色模式';
}

updateThemeButton();
theme.hidden = false;
theme.addEventListener('click', () => {
    const dark = document.documentElement.dataset.theme !== 'dark';
    document.documentElement.dataset.theme = dark ? 'dark' : 'light';
    updateThemeButton();
    try {
        localStorage.setItem('portal-theme', document.documentElement.dataset.theme);
    } catch {}
});

const receipt = document.querySelector('#feedback .success');
if (receipt) {
    receipt.focus({preventScroll: true});
    receipt.scrollIntoView({block: 'nearest'});
}

function filterNotices() {
    const term = search.value.trim().toLowerCase();
    let visible = 0;
    for (const notice of notices) {
        const matchesTerm = notice.textContent.toLowerCase().includes(term);
        const matchesCategory = !category.value || notice.dataset.category === category.value;
        notice.hidden = !(matchesTerm && matchesCategory);
        if (!notice.hidden) visible += 1;
    }
    document.querySelector('#notice-count').textContent = `${visible} 条`;
    document.querySelector('#notice-empty').hidden = visible > 0;
}

if (notices.length) {
    noticeTools.hidden = false;
    search.addEventListener('input', filterNotices);
    category.addEventListener('change', filterNotices);
}

if (typeof TextEncoder === 'function') {
    const message = document.querySelector('#message');
    const count = document.querySelector('#message-count');
    const warning = document.querySelector('#message-error');
    const encoder = new TextEncoder();
    function updateMessage() {
        // PHP trim() removes this exact set before applying its byte limit.
        const trimmed = message.value.replace(/^[ \t\n\r\0\x0B]+|[ \t\n\r\0\x0B]+$/g, '');
        const bytes = encoder.encode(trimmed.replace(/\r?\n/g, '\r\n')).length;
        const tooLong = bytes > 600;
        count.textContent = `${bytes} / 600 字节`;
        warning.hidden = !tooLong;
        message.setCustomValidity(tooLong ? warning.textContent : (bytes ? '' : '请输入留言。'));
        message.setAttribute('aria-invalid', String(tooLong));
    }
    count.hidden = false;
    message.addEventListener('input', updateMessage);
    updateMessage();
}
