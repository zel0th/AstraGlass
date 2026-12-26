// AstraGlass bridge. Copyright 2026 AstraGlass contributors.
// SPDX-License-Identifier: AGPL-3.0-or-later
// Astrolog remains unchanged in Upstream; this entry point only serializes
// the positions and aspect grid computed by its own calculation routines.
#include "astrolog.h"
#include <cstring>
#include <cmath>

int AstrologMain(int argc, char **argv);

// Called by the build-copy transit printer, never by ordinary reports.
// IDs and candidate times are Astrolog's actual search results; the Swift
// app refines a selected candidate against fresh positions before jumping.
static bool emitTransitEvents = false;
void AstraGlassTransitFinished() {
  if (emitTransitEvents) printf("\nASTRAGLASS_TRANSIT_END\n");
}
void AstraGlassTransitEvent(int month, int day, int year, double hours,
                           int source, int aspect, int dest) {
  if (!emitTransitEvents || aspect < 1 || aspect > 24) return;
  printf("\nASTRAGLASS_TRANSIT %d %d %d %.10f %d %d %d\n",
         year, month, day, hours, dest, source, aspect);
}


int main(int argc, char **argv) {
  // The host supplies a controlled resource working directory. Astrolog's
  // legacy 255-byte ephemeris path buffer concatenates argv[0] repeatedly for
  // each relative -Yi directory; app paths with spaces can exceed that buffer.
  // Use the resource directory and ASTROLOG path, never the app's long path.
  argv[0] = (char *)"astrolog";
  if (argc > 1 && strcmp(argv[1], "--transit-events") == 0) {
    emitTransitEvents = true;
    for (int i = 1; i < argc; ++i) argv[i] = argv[i + 1];
    return AstrologMain(argc - 1, argv);
  }
  const bool comparison = argc > 1 && strcmp(argv[1], "--comparison-json") == 0;
  if (argc < 2 || (strcmp(argv[1], "--json") != 0 && !comparison))
    return AstrologMain(argc, argv);
  InitProgram();
  is.szProgName = argv[0];
  FProcessSwitchFile(DEFAULT_INFOFILE, NULL);
  ciTran = ciHexa = ciFive = ciFour = ciThre = ciTwin = ciMain = ciCore;
  if (!FProcessSwitches(argc - 1, argv + 1) || !is.fHaveInfo)
    return 2;
  us.fAnsiColor = us.fAnsiChar = fFalse;
  for (int i = cuspLo; i <= cObj; ++i) {
    if ((!us.fCusp && FBetween(i, cuspLo, cuspHi)) ||
        (!us.fUranian && FBetween(i, uranLo, uranHi)) ||
        (!us.fDwarf && FBetween(i, dwarfLo, dwarfHi)) ||
        (!us.fMoons && FBetween(i, moonsLo, moonsHi)) ||
        (!us.fCOB && FBetween(i, cobLo, cobHi)) ||
        (!us.fStar && FBetween(i, starLo, starHi)))
      ignore[i] = ignore2[i] = fTrue;
  }
  byte previousIgnore[objMax];
  memcpy(previousIgnore, ignore, sizeof(previousIgnore));
  ciMain = ciCore;
  if (us.fStar) EnsureStarBright();
  if (us.nRel) CastRelation(); else CastChart(1);
  if (comparison) {
    if (!us.nRel || !FCreateGridRelation(fFalse)) return 3;
    // Relationship grids put chart #1 on Y, chart #2 on X. Keep
    // both directions and self-pairs: Sun(1)-Moon(2) != Moon(1)-Sun(2).
    printf("{\"aspects\":[");
    bool comma = false;
    for (int y = 0; y <= is.nObj; ++y) if (!FIgnore(y))
      for (int x = 0; x <= is.nObj; ++x) if (!FIgnore2(x) && grid->n[x][y]) {
        if (comma) printf(","); comma = true;
        int a = grid->n[x][y];
        printf("{\"first\":%d,\"second\":%d,\"kind\":%d,\"angle\":%.8f,\"orb\":%.8f}",
          y, x, a, rAspAngle[a], grid->v[x][y]);
      }
    printf("]}\n");
    FinalizeProgram(fFalse);
    return 0;
  }
  if (!FCreateGrid(fFalse)) return 3;
  printf("{\"engine\":\"Astrolog 8.00\",\"julianDay\":%.10f,\"positions\":[", JulianDayFromTime(is.T));
  bool comma = false;
  for (int i = 0; i <= is.nObj; ++i) {
    if (FIgnore(i)) continue;
    if (comma) printf(","); comma = true;
    printf("{\"id\":%d,\"longitude\":%.10f,\"latitude\":%.10f,\"speed\":%.10f,\"house\":%d",
      i, planet[i], planetalt[i], ret[i], inhouse[i]);
    if (FStar(i)) {
      // Standard catalog names are fixed ASCII strings, not user input.
      printf(",\"fixedStarName\":\"%s\"", szObjName[i]);
      const real magnitude = rStarBright[i - oNorm];
      if (std::isfinite(magnitude) && magnitude != rStarNot)
        printf(",\"magnitude\":%.3f", magnitude);
      else printf(",\"magnitude\":null");
    }
    printf("}");
  }
  printf("],\"houseCusps\":[");
  for (int i = 1; i <= 12; ++i) printf("%s%.10f", i > 1 ? "," : "", chouse[i]);
  printf("],\"ascendant\":%.10f,\"midheaven\":%.10f,\"aspects\":[", is.Asc, is.MC); comma = false;
  for (int y = 0; y <= is.nObj; ++y) if (!FIgnore(y))
    for (int x = 0; x < y; ++x) if (!FIgnore(x) && grid->n[x][y]) {
      if (comma) printf(","); comma = true;
      int a = grid->n[x][y];
      printf("{\"first\":%d,\"second\":%d,\"kind\":%d,\"angle\":%.8f,\"orb\":%.8f}",
        x, y, a, rAspAngle[a], grid->v[x][y]);
    }
  printf("],\"unavailableObjects\":["); comma = false;
  for (int i = 0; i <= is.nObj; ++i) if (!previousIgnore[i] && ignore[i]) {
    if (comma) printf(","); comma = true; printf("%d", i);
  }
  printf("]}\n");
  FinalizeProgram(fFalse);
  return 0;
}
