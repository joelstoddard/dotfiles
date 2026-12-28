# awk -v epoch=<unix seconds> -v lat=<deg> -v lon=<deg> -f sun-elevation.awk
# Prints the sun's apparent elevation in degrees, refraction included.
# A port of calcAzEl from NOAA's solar calculator, https://gml.noaa.gov/grad/solcalc/
# See docs/specs/2026-11-07-macos-day-night-automation-design.md

function rad(d) { return d * PI / 180 }
function deg(r) { return r * 180 / PI }
function tan(x) { return sin(x) / cos(x) }
function asin(x) { return atan2(x, sqrt(1 - x * x)) }
function acos(x) { return atan2(sqrt(1 - x * x), x) }

function refraction(e,   te, c) {
  if (e > 85) return 0
  te = tan(rad(e))
  if (e > 5) c = 58.1 / te - 0.07 / te ^ 3 + 0.000086 / te ^ 5
  else if (e > -0.575) c = 1735 + e * (-518.2 + e * (103.4 + e * (-12.79 + e * 0.711)))
  else c = -20.774 / te
  return c / 3600
}

BEGIN {
  PI = atan2(0, -1)
  t = (epoch / 86400 + 2440587.5 - 2451545) / 36525

  l0 = 280.46646 + t * (36000.76983 + t * 0.0003032)
  l0 -= 360 * int(l0 / 360)
  m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
  ecc = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
  centre = sin(rad(m)) * (1.914602 - t * (0.004817 + 0.000014 * t)) \
    + sin(rad(2 * m)) * (0.019993 - 0.000101 * t) + sin(rad(3 * m)) * 0.000289
  omega = 125.04 - 1934.136 * t
  lambda = l0 + centre - 0.00569 - 0.00478 * sin(rad(omega))
  seconds = 21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))
  obliq = 23 + (26 + seconds / 60) / 60 + 0.00256 * cos(rad(omega))
  decl = deg(asin(sin(rad(obliq)) * sin(rad(lambda))))

  y = tan(rad(obliq) / 2) ^ 2
  eqtime = 4 * deg(y * sin(2 * rad(l0)) - 2 * ecc * sin(rad(m)) \
    + 4 * ecc * y * sin(rad(m)) * cos(2 * rad(l0)) \
    - 0.5 * y * y * sin(4 * rad(l0)) - 1.25 * ecc * ecc * sin(2 * rad(m)))

  minutes = (epoch % 86400) / 60
  solar = minutes + eqtime + 4 * lon
  solar -= 1440 * int(solar / 1440)
  hour = solar / 4 - 180
  if (hour < -180) hour += 360

  csz = sin(rad(lat)) * sin(rad(decl)) + cos(rad(lat)) * cos(rad(decl)) * cos(rad(hour))
  if (csz > 1) csz = 1
  if (csz < -1) csz = -1
  e = 90 - deg(acos(csz))
  printf "%.3f\n", e + refraction(e)
}
