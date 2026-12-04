defmodule PyroManiac.Import.XlsxTest do
  use ExUnit.Case, async: true

  alias PyroManiac.Import.Xlsx

  @ns ~s(xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main")
  @rel_ns ~s(xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships")

  # A workbook as a spreadsheet writes it: shared strings (one rich), a
  # date style, a boolean, an inline string, a gap and a second sheet.
  defp workbook do
    files = [
      {~c"xl/workbook.xml",
       ~s(<?xml version="1.0"?><workbook #{@ns} #{@rel_ns}><sheets>) <>
         ~s(<sheet name="Stock" sheetId="1" r:id="rId7"/><sheet name="Other" sheetId="2" r:id="rId8"/>) <>
         "</sheets></workbook>"},
      {~c"xl/_rels/workbook.xml.rels",
       ~s(<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">) <>
         ~s(<Relationship Id="rId8" Target="worksheets/sheet1.xml" Type="x"/>) <>
         ~s(<Relationship Id="rId7" Target="worksheets/sheet2.xml" Type="x"/>) <>
         "</Relationships>"},
      {~c"xl/sharedStrings.xml",
       ~s(<?xml version="1.0"?><sst #{@ns}><si><t>Name</t></si><si><t>Stock kg</t></si>) <>
         "<si><r><t>Pilsner </t></r><r><t>malt</t></r><rPh><t>x</t></rPh></si>" <>
         "<si><t>Arrived</t></si><si><t>Organic</t></si></sst>"},
      {~c"xl/styles.xml",
       ~s(<?xml version="1.0"?><styleSheet #{@ns}><numFmts count="1"><numFmt numFmtId="164" formatCode="yyyy\\-mm\\-dd"/></numFmts>) <>
         ~s(<cellXfs count="3"><xf numFmtId="0"/><xf numFmtId="164"/><xf numFmtId="14"/></cellXfs></styleSheet>)},
      {~c"xl/worksheets/sheet2.xml",
       ~s(<?xml version="1.0"?><worksheet #{@ns}><sheetData>) <>
         ~s(<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>3</v></c><c r="D1" t="s"><v>4</v></c></row>) <>
         ~s(<row r="2"><c r="A2" t="s"><v>2</v></c><c r="B2"><v>12.5</v></c><c r="C2" s="1"><v>46113</v></c><c r="D2" t="b"><v>1</v></c></row>) <>
         ~s(<row r="4"><c r="A4" t="inlineStr"><is><t>Cascade</t></is></c><c r="B4"><v>3.0</v></c><c r="C4" s="2"><v>46113.5</v></c></row>) <>
         "</sheetData></worksheet>"},
      {~c"xl/worksheets/sheet1.xml",
       ~s(<?xml version="1.0"?><worksheet #{@ns}><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>No</t></is></c></row></sheetData></worksheet>)}
    ]

    {:ok, {_name, zip}} = :zip.create(~c"book.xlsx", files, [:memory])
    zip
  end

  test "the first sheet's rows as text, as a CSV gives them" do
    assert {:ok,
            [
              ["Name", "Stock kg", "Arrived", "Organic"],
              ["Pilsner malt", "12.5", "2026-04-01", "true"],
              ["Cascade", "3", "2026-04-01T12:00:00"]
            ]} = Xlsx.rows(workbook())
  end

  test "reads what the export writes" do
    file = PyroManiac.Export.xlsx([["Name", "Stock"], ["Pils", 25], ["Hops", Decimal.new("1.5")]])
    assert {:ok, [["Name", "Stock"], ["Pils", "25"], ["Hops", "1.5"]]} = Xlsx.rows(file)
  end

  test "a file that is not a workbook" do
    assert {:error, "the file is not an XLSX workbook"} = Xlsx.rows("name,stock\n")

    {:ok, {_, zip}} = :zip.create(~c"x.zip", [{~c"a.txt", "a"}], [:memory])
    assert {:error, "the workbook has no sheet"} = Xlsx.rows(zip)
  end

  test "an entity declaration is refused" do
    xml =
      ~s(<?xml version="1.0"?><!DOCTYPE x [<!ENTITY a "aaaa">]><worksheet #{@ns}><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>&a;</t></is></c></row></sheetData></worksheet>)

    {:ok, {_, zip}} = :zip.create(~c"x.zip", [{~c"xl/worksheets/sheet1.xml", xml}], [:memory])
    assert {:error, "the workbook could not be read"} = Xlsx.rows(zip)
  end
end
