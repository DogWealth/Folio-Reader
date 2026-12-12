export const logo = `<svg width="26" height="26" viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M4 5.6c0-1 .8-1.7 1.8-1.5L14 7v17L4 20.5zM14 7l8.2-2.9c1-.2 1.8.5 1.8 1.5v14.9L14 24"/><path d="m9 10 5 1.8 5-1.8m-10 5 5 1.8"/></svg>`
// Small line illustrations are shared by list and grid view.
const shapes = [
  '<path d="M3 21h24M3 21C12 21 10 7 15 7s3 14 12 14M15 9v13" />',
  '<path d="M5 5v20h20M7 22C9 12 16 8 25 6M7 6c11 2 15 8 18 16"/>',
  '<path d="M3 11 15 4l12 7H3ZM5 25h20M8 14v8m7-8v8m7-8v8"/>',
  '<rect x="6" y="4" width="18" height="22" rx="2"/><path d="M10 10h10m-10 5h10m-10 5h5"/>',
  '<path d="M4 23V7M4 23h22M7 18l6-6 5 3 7-9m-6 0h6v6"/>',
  '<rect x="3" y="7" width="24" height="16" rx="3"/><circle cx="15" cy="15" r="4"/><path d="M7 15h.5m15 0h.5"/>',
  '<path d="M4 10h21l-5-5m6 15H5l5 5M6 26 24 4"/>',
  '<path d="m15 3 12 7-12 7L3 10zM3 15l12 7 12-7M3 20l12 7 12-7"/>',
  '<path d="M13 5a10 10 0 1 0 12 12H13ZM17 3v10h10A11 11 0 0 0 17 3Z"/>',
  '<path d="M15 4v21m-6 0h12M5 9l20-3M7 9 3 18h8L7 9m16-2-4 9h8l-4-9"/>',
  '<path d="M6 4h12l6 6v16H6zM18 4v6h6m-14 5h10m-10 5h6"/>',
]
export function binding(n) {
  return `<div class="binding"><svg viewBox="0 0 30 30" fill="none" stroke="currentColor" stroke-width="1.55" stroke-linecap="round" stroke-linejoin="round">${shapes[n - 1] || shapes[10]}</svg></div>`
}
