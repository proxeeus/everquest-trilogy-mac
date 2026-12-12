#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_MODULE_H
#include <stdio.h>
#include <string.h>
/* rend <font> <ppem> <text>: prints width height then rows of 0/1, as the client's text code draws it */
int main(int c, char **v) { FT_Library L; FT_Face f; FT_Init_FreeType(&L); FT_UInt i35 = 35; FT_Property_Set(L, "truetype", "interpreter-version", &i35); FT_New_Face(L, v[1], 0, &f); int p = atoi(v[2]); FT_Set_Pixel_Sizes(f, 0, p); static unsigned char b[64][2000]; int x = 4;
  for (unsigned char *s = (void*)v[3]; *s; s++) { FT_Load_Char(f, *s, FT_LOAD_TARGET_MONO | FT_LOAD_RENDER); FT_GlyphSlot g = f->glyph; for (int j = 0; j < (int)g->bitmap.rows; j++) for (int i = 0; i < (int)g->bitmap.width; i++) if (g->bitmap.buffer[j*g->bitmap.pitch+i/8] & (0x80>>(i&7))) b[40-g->bitmap_top+j][x+g->bitmap_left+i] = 1; x += g->advance.x >> 6; }
  printf("%d 64\n", x + 4); for (int j = 0; j < 64; j++) { for (int i = 0; i < x + 4; i++) putchar('0' + b[j][i]); putchar('\n'); } }
