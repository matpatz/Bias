/**
 * The Bias mark, used by every page header. It is the same artwork as the
 * favicon (web/public/assets/zamazenta.png), so the browser tab and the header
 * agree, and BASE_URL keeps the URL right whether the app is served from the
 * root or from a subpath.
 */
const LOGO_SRC = `${import.meta.env.BASE_URL}assets/zamazenta.png`

export function BrandMark() {
  return <img src={LOGO_SRC} alt="" className="size-7 rounded-md object-contain" />
}
