# NvmStart/NvmEnd 可由命令行传入；未传入时自动从脚本同目录 config.json 读取
param([Parameter(Mandatory=$true,Position=0)][string]$HexFile, [int]$NvmStart, [int]$NvmEnd, [string]$Output="NVM_Report.md")
$configPath=Join-Path $PSScriptRoot 'config.json'
if(-not$PSBoundParameters.ContainsKey('NvmStart') -and -not$PSBoundParameters.ContainsKey('NvmEnd') -and (Test-Path $configPath)){
    $cfg=Get-Content $configPath -Raw|ConvertFrom-Json
    $NvmStart=[int]$cfg.NvmStart;$NvmEnd=[int]$cfg.NvmEnd
}

function GetFlashByte($addr){if($flashMemory.ContainsKey($addr)){$flashMemory[$addr]}else{0xFF}}
function GetFlashBytes($startAddr,$count){$result=@();for($i=0;$i-lt$count;$i++){$result+=GetFlashByte($startAddr+$i)};return $result}
function ReadUInt16LE($byteArr,$offset){$byteArr[$offset]+$byteArr[$offset+1]*256}
function ReadUInt32LE($startAddr){$byteArr=GetFlashBytes $startAddr 4;$byteArr[0]+$byteArr[1]*256+$byteArr[2]*65536+$byteArr[3]*16777216}
function FormatHexBytes($byteArr){($byteArr|ForEach-Object{"{0:X2}"-f$_})-join' '}

Write-Host "[1/7] 解析HEX文件..." -ForegroundColor Cyan
$flashMemory=@{};$extendedLinearBase=0;$hexReader=[System.IO.StreamReader]::new($HexFile)
while(($hexLine=$hexReader.ReadLine())-ne$null){$hexLine=$hexLine.Trim();if($hexLine.Length-lt11-or$hexLine[0]-ne':'){continue};$recordByteCount=[Convert]::ToInt32($hexLine.Substring(1,2),16);$recordOffset=[Convert]::ToInt32($hexLine.Substring(3,4),16);$recordType=[Convert]::ToInt32($hexLine.Substring(7,2),16);if($recordType-eq0){$flashAddress=$extendedLinearBase+$recordOffset;for($i=0;$i-lt$recordByteCount;$i++){$flashMemory[$flashAddress+$i]=[Convert]::ToInt32($hexLine.Substring(9+$i*2,2),16)}}elseif($recordType-eq2){$extendedLinearBase=[Convert]::ToInt32($hexLine.Substring(9,4),16)*16}elseif($recordType-eq4){$extendedLinearBase=[Convert]::ToInt32($hexLine.Substring(9,$recordByteCount*2),16)*65536}}
$hexReader.Close();Write-Host "  读取 $($flashMemory.Count) 字节"

Write-Host "[2/7] 扫描NVM页面..." -ForegroundColor Cyan
$totalNvmSize=$NvmEnd-$NvmStart+1
if(($totalNvmSize%2)-ne0){Write-Host "  警告: NVM区域大小 $totalNvmSize 为奇数，无法等分为两个虚拟页" -ForegroundColor Yellow}
$pageSize=[int][Math]::Floor($totalNvmSize/2)
$page1Start=$NvmStart;$page1End=$NvmStart+$pageSize-1;$page2Start=$NvmStart+$pageSize;$page2End=$NvmEnd
$page1HasData=$false;for($addr=$page1Start;$addr-le$page1End;$addr++){if((GetFlashByte $addr)-ne0xFF){$page1HasData=$true;break}}
$page2HasData=$false;for($addr=$page2Start;$addr-le$page2End;$addr++){if((GetFlashByte $addr)-ne0xFF){$page2HasData=$true;break}}
$activePageNumber=0;$activePageStart=0;$activePageEnd=0;$activePageCounter=0;$activeTableVersion=0
# Pick page with higher PC (PC increments on each page copy); blank pages have PC=0xFFFFFFFF
$page1Counter=if($page1HasData){ReadUInt32LE $page1Start}else{0xFFFFFFFE}
$page2Counter=if($page2HasData){ReadUInt32LE $page2Start}else{0xFFFFFFFE}
if($page1Counter -eq 0xFFFFFFFF){$page1HasData=$false}; if($page2Counter -eq 0xFFFFFFFF){$page2HasData=$false}
if($page1HasData -and $page2HasData){if($page1Counter -gt $page2Counter){$activePageNumber=1;$activePageStart=$page1Start;$activePageEnd=$page1End}else{$activePageNumber=2;$activePageStart=$page2Start;$activePageEnd=$page2End}}
elseif($page1HasData){$activePageNumber=1;$activePageStart=$page1Start;$activePageEnd=$page1End}
elseif($page2HasData){$activePageNumber=2;$activePageStart=$page2Start;$activePageEnd=$page2End}
$activePageCounter=ReadUInt32LE $activePageStart;$activeTableVersion=ReadUInt32LE ($activePageStart+4)
if($activePageNumber -eq 0){
    Write-Host "  NVM区域为空，无可解析数据" -ForegroundColor Yellow
    exit 0
}
$tailPageCounter=ReadUInt32LE ($activePageEnd-15);$tailTableVersion=ReadUInt32LE ($activePageEnd-11)
$pageIsValid=($activePageCounter-eq$tailPageCounter)
Write-Host "  活动页: 页面$activePageNumber (0x$($activePageStart.ToString('X5'))-0x$($activePageEnd.ToString('X5')))"
Write-Host "  PC=$activePageCounter  表版本=$activeTableVersion  有效=$pageIsValid"

Write-Host "[3/7] 识别布局..." -ForegroundColor Cyan
$mitStartAddr=0
for($addr=$activePageStart+16;$addr-lt$activePageEnd;$addr+=16){
    $vsb=GetFlashByte $addr;$veb=GetFlashByte ($addr+7)
    if($vsb-eq$veb -and ($vsb-eq0xAA -or $vsb-eq0x55)){$mitStartAddr=$addr;break}
}
$lastMitAddress=0
for($addr=$mitStartAddr;$addr-lt$activePageEnd-8;$addr+=16){
    $vsb=GetFlashByte $addr;$veb=GetFlashByte ($addr+7)
    if($vsb-eq$veb -and ($vsb-eq0xAA -or $vsb-eq0x55)){$lastMitAddress=$addr}
}
$mitEndAddr=$lastMitAddress+7
$recordStartAddr=0
for($addr=$mitEndAddr+1;$addr-lt$activePageEnd-16;$addr++){if((GetFlashByte $addr)-ne0xFF){$recordStartAddr=$addr;break}}
$recordEndAddr=0
for($addr=$activePageEnd-17;$addr-gt$mitEndAddr;$addr--){if((GetFlashByte $addr)-ne0xFF){$recordEndAddr=$addr;break}}
if($recordStartAddr-eq0){$recordStartAddr=$recordEndAddr}
Write-Host "  MIT区: 0x$($mitStartAddr.ToString('X5'))-0x$($mitEndAddr.ToString('X5'))"
Write-Host "  数据区: 0x$($recordStartAddr.ToString('X5'))-0x$($recordEndAddr.ToString('X5'))"

Write-Host "[4/7] 解析Flash NVM表..." -ForegroundColor Cyan
$flashTableStartAddr=0;$flashTableEndAddr=0;$flashTableEntries=@()
for($addr=$activePageStart+16;$addr-lt$mitStartAddr-8;$addr++){
    if((GetFlashByte $addr)-eq0x54 -and (GetFlashByte ($addr+1))-eq0x42){$flashTableStartAddr=$addr;break}
}
if($flashTableStartAddr-gt0){
    for($addr=$flashTableStartAddr+2;$addr-lt$mitStartAddr-2;$addr++){
        if((GetFlashByte $addr)-eq0x54 -and (GetFlashByte ($addr+1))-eq0x42){$flashTableEndAddr=$addr;break}
    }
    if($flashTableEndAddr-gt$flashTableStartAddr){
        $tableCursor=$flashTableStartAddr+2
        while($tableCursor+7 -le $flashTableEndAddr){
            $rawEntryBytes=GetFlashBytes $tableCursor 8
            $entryId=ReadUInt16LE $rawEntryBytes 0
            if($entryId -eq 0xFFFE -or $entryId -eq 0xFFFF){$tableCursor+=8;continue}
            $entryTypeCode=ReadUInt16LE $rawEntryBytes 2; $elementCount=ReadUInt16LE $rawEntryBytes 4; $entryElemSize=ReadUInt16LE $rawEntryBytes 6
            $entryTypeLabel=switch($entryTypeCode){0{"镜像"}1{"非镜像"}2{"非镜像+自动恢复"}default{"类型$entryTypeCode"}}
            $flashTableEntries+=@{EntryID=$entryId;Type=$entryTypeCode;TypeStr=$entryTypeLabel;ElemCnt=$elementCount;ElemSz=$entryElemSize}
            $tableCursor+=8
        }
    }
}
Write-Host "  Flash表条目: $($flashTableEntries.Count) 个"

Write-Host "[5/7] 解析MIT..." -ForegroundColor Cyan
$allMits=@();$dataMits=@();$deletedMits=@()
for($addr=$mitStartAddr;$addr-le$mitEndAddr;$addr+=16){
    $vsb=GetFlashByte $addr;$veb=GetFlashByte ($addr+7)
    if($vsb-ne$veb -or ($vsb-ne0xAA -and $vsb-ne0x55)){continue}
    $rawEntryBytes=GetFlashBytes $addr 8
    $mitEntryId=ReadUInt16LE $rawEntryBytes 1;$mitElementIndex=ReadUInt16LE $rawEntryBytes 3;$mitRecordOffset=ReadUInt16LE $rawEntryBytes 5
    $isDeleted=($mitRecordOffset-eq0)
    $mitObj=[PSCustomObject]@{
        MitAddress=$addr;EntryId=$mitEntryId;ElementIndex=$mitElementIndex;RecordOffset=$mitRecordOffset
        RecordAddress=$(if($isDeleted){0}else{$activePageStart+$mitRecordOffset})
        RecordType=$(if($vsb-eq0x55){"完整"}else{"单个"})
        IsDeleted=$isDeleted
    }
    $allMits+=$mitObj
    if($isDeleted){$deletedMits+=$mitObj}else{$dataMits+=$mitObj}
}
Write-Host "  总计: $($allMits.Count) (数据: $($dataMits.Count), 删除: $($deletedMits.Count))"

Write-Host "[6/7] 计算元素大小..." -ForegroundColor Cyan
$elementSizeByEntryId=@{}
foreach($tableEntry in $flashTableEntries){
    $elementSizeByEntryId[$tableEntry.EntryID]=$tableEntry.ElemSz
}
$uniqueRecordAddrs=@{};foreach($mit in $dataMits){$uniqueRecordAddrs[$mit.RecordAddress]=$true};$sortedRecordAddrs=@($uniqueRecordAddrs.Keys|Sort)
$inferredRecordSizes=@{}
foreach($recordAddr in $sortedRecordAddrs){
    $elemSize=0
    $nextRecordAddr=$sortedRecordAddrs|Where-Object{$_ -gt $recordAddr}|Select-Object -First 1
    $maxGapBytes=256;if($nextRecordAddr){$maxGapBytes=[Math]::Min(256,$nextRecordAddr-$recordAddr)}
    while($elemSize -lt $maxGapBytes){
        $byte=GetFlashByte($recordAddr+$elemSize)
        if($byte -eq 0xFF -and (GetFlashByte($recordAddr+$elemSize+1)) -eq 0xFF){break}
        $elemSize++
    }
    $inferredRecordSizes[$recordAddr]=[Math]::Max(1,$elemSize)
}
$groupsByEntryId=$allMits|Group-Object EntryId|Sort-Object{[int]$_.Name}
foreach($entryGroup in $groupsByEntryId){
    $entryId=[int]$entryGroup.Name
    if($elementSizeByEntryId.ContainsKey($entryId) -and $elementSizeByEntryId[$entryId]-gt0){continue}
    $candidateSizes=@()
    foreach($mit in $entryGroup.Group){
        if(-not$mit.IsDeleted -and $inferredRecordSizes.ContainsKey($mit.RecordAddress)){$candidateSizes+=$inferredRecordSizes[$mit.RecordAddress]}
    }
    $candidateSizes=@($candidateSizes|Where-Object{$_-gt0})
    if($candidateSizes.Count-gt0){$elementSizeByEntryId[$entryId]=[int](($candidateSizes|Group-Object|Sort-Object Count -Descending|Select-Object -First 1).Name)}
    else{$elementSizeByEntryId[$entryId]=0}
}
Write-Host "  $($groupsByEntryId.Count) 个条目"

Write-Host "[7/7] 生成报告..." -ForegroundColor Cyan
$reportBuilder=New-Object System.Text.StringBuilder
function AppendReportLine($text){[void]$reportBuilder.AppendLine($text)}
AppendReportLine "# NXP NVM Flash 分析报告"; AppendReportLine ""
AppendReportLine "**文件**: $(Split-Path $HexFile -Leaf)"
AppendReportLine "**NVM区域**: 0x$($NvmStart.ToString('X5')) - 0x$($NvmEnd.ToString('X5'))"
AppendReportLine "**日期**: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"; AppendReportLine ""

AppendReportLine "## 概览"; AppendReportLine ""
AppendReportLine "| 项目 | 详情 |"
AppendReportLine "|------|------|"
$page1Status=if($activePageNumber-eq1){'活动页'}elseif($page1HasData){'旧数据页'}else{'空白页'}
$page2Status=if($activePageNumber-eq2){'活动页'}elseif($page2HasData){'旧数据页'}else{'空白页'}
$page1Detail=if($page1HasData){"PC=$(ReadUInt32LE $page1Start), TV=$(ReadUInt32LE ($page1Start+4)), EndPC=$(ReadUInt32LE ($page1End-15)), $(if((ReadUInt32LE $page1Start)-eq(ReadUInt32LE ($page1End-15))){'有效'}else{'无效'})"}else{"空白 (全0xFF)"}
$page2Detail=if($page2HasData){"PC=$(ReadUInt32LE $page2Start), TV=$(ReadUInt32LE ($page2Start+4)), EndPC=$(ReadUInt32LE ($page2End-15)), $(if((ReadUInt32LE $page2Start)-eq(ReadUInt32LE ($page2End-15))){'有效'}else{'无效'})"}else{"空白 (全0xFF)"}
AppendReportLine "| 页面1 ($page1Status) | 0x$($page1Start.ToString('X5'))-0x$($page1End.ToString('X5')), $page1Detail |"
AppendReportLine "| 页面2 ($page2Status) | 0x$($page2Start.ToString('X5'))-0x$($page2End.ToString('X5')), $page2Detail |"
AppendReportLine "| NVM页头 | PC(4B) + TableVersion(4B) + 填充(8B) = 16B，页首页尾各一份 |"
AppendReportLine "| MIT区域 | 0x$($mitStartAddr.ToString('X5')) - 0x$($mitEndAddr.ToString('X5')) (每个8B, 16B对齐) |"
AppendReportLine "| 记录数据 | 0x$($recordStartAddr.ToString('X5')) - 0x$($recordEndAddr.ToString('X5')) |"
AppendReportLine "| MIT总数 | $($allMits.Count) (数据: $($dataMits.Count), 删除: $($deletedMits.Count)) |"
AppendReportLine "| 唯一条目 | $($groupsByEntryId.Count) |"; AppendReportLine ""

if($flashTableEntries.Count-gt0){
    AppendReportLine "## Flash NVM表"; AppendReportLine ""
    AppendReportLine "| 条目ID | 类型 | 元素数 | 元素大小 |"
    AppendReportLine "|------|------|---------|--------|"
    foreach($tableEntry in $flashTableEntries){
        AppendReportLine "| 0x$($tableEntry.EntryID.ToString('X4')) | $($tableEntry.TypeStr) | $($tableEntry.ElemCnt) | $($tableEntry.ElemSz) |"
    }
    AppendReportLine ""
}

AppendReportLine "## 条目摘要"; AppendReportLine ""
AppendReportLine "| 条目ID | MIT数 | 数据 | 删除 | 元素大小 | 元素索引范围 | 最新记录 |"
AppendReportLine "|---------|------|------|-----|--------|---------------|---------------|"
foreach($entryGroup in $groupsByEntryId){
    $entryId=[int]$entryGroup.Name;$totalMitCount=$entryGroup.Group.Count
    $dataMitCount=@($entryGroup.Group|Where-Object{-not$_.IsDeleted}).Count;$deletedMitCount=@($entryGroup.Group|Where-Object{$_.IsDeleted}).Count
    $elemSize=if($elementSizeByEntryId.ContainsKey($entryId)){$elementSizeByEntryId[$entryId]}else{0}
    $minElementIndex=($entryGroup.Group|Measure-Object ElementIndex -Minimum).Minimum;$maxElementIndex=($entryGroup.Group|Measure-Object ElementIndex -Maximum).Maximum
    $sortedByMitAddrDesc=$entryGroup.Group|Sort-Object MitAddress -Descending
    $latestRecordAddr=if($sortedByMitAddrDesc[0].IsDeleted){"--"}else{"0x$($sortedByMitAddrDesc[0].RecordAddress.ToString('X5'))"}
    AppendReportLine "| 0x$($entryId.ToString('X4')) ($entryId) | $totalMitCount | $dataMitCount | $deletedMitCount | $elemSize | $minElementIndex-$maxElementIndex | $latestRecordAddr |"
}
AppendReportLine ""

foreach($entryGroup in $groupsByEntryId){
    $entryId=[int]$entryGroup.Name;$mitsSortedNewest=@($entryGroup.Group|Sort-Object MitAddress -Descending);$groupDataMits=@($mitsSortedNewest|Where-Object{-not$_.IsDeleted});$groupDeletedMits=@($mitsSortedNewest|Where-Object{$_.IsDeleted})
    $elemSize=if($elementSizeByEntryId.ContainsKey($entryId) -and $elementSizeByEntryId[$entryId]-gt0){$elementSizeByEntryId[$entryId]}else{64}
    $tableInfoNote=""
    if($flashTableEntries.Count-gt0){
        $tableEntry=$flashTableEntries|Where-Object{$_.EntryID -eq $entryId}
        if($tableEntry){$tableInfoNote=" (Flash表: $($tableEntry.TypeStr), 元素数=$($tableEntry.ElemCnt), 元素大小=$($tableEntry.ElemSz))"}
    }
    AppendReportLine "---"; AppendReportLine ""; AppendReportLine "## 条目 ID: 0x$($entryId.ToString('X4')) ($entryId)$tableInfoNote"; AppendReportLine ""
    AppendReportLine "| 属性 | 值 |"; AppendReportLine "|------|----|"
    AppendReportLine "| MIT总数 | $($mitsSortedNewest.Count) |"; AppendReportLine "| 数据记录 | $($groupDataMits.Count) |"
    $deleteNote=if($groupDeletedMits.Count-gt0){"$($groupDeletedMits.Count) (recordOffset=0x0000 = 已注销)"}else{"无"}
    AppendReportLine "| 删除标记 | $deleteNote |"
    AppendReportLine "| 推断元素大小 | $elemSize 字节 |"; AppendReportLine ""

    if($groupDataMits.Count-gt0){
        $latestMitByElement=@{}
        foreach($mit in $groupDataMits){
            $elementIdx=$mit.ElementIndex
            if(-not$latestMitByElement.ContainsKey($elementIdx) -or $mit.MitAddress-gt$latestMitByElement[$elementIdx].MitAddress){$latestMitByElement[$elementIdx]=$mit}
        }
        $maxElementIdx=($latestMitByElement.Keys|Measure-Object -Maximum).Maximum;$combinedSize=($maxElementIdx+1)*$elemSize
        $reconstructedBytes=@(0xFF)*$combinedSize
        foreach($pair in $latestMitByElement.GetEnumerator()){
            $elementIdx=$pair.Key;$owningMit=$pair.Value
            $elementBytes=GetFlashBytes $owningMit.RecordAddress $elemSize
            for($i=0;$i-lt$elementBytes.Length -and ($elementIdx*$elemSize+$i)-lt$reconstructedBytes.Length;$i++){
                $reconstructedBytes[$elementIdx*$elemSize+$i]=$elementBytes[$i]
            }
        }
        AppendReportLine "### 当前值 (从 $($latestMitByElement.Count) 个最新MIT重建)"; AppendReportLine ""; AppendReportLine '```'
        $hexStr=(($reconstructedBytes|ForEach-Object{"{0:X2}"-f$_})-join' ')
        AppendReportLine $hexStr
        AppendReportLine '```'; AppendReportLine ""
        AppendReportLine "### 逐元素值"; AppendReportLine ""
        foreach($elementIdx in ($latestMitByElement.Keys|Sort-Object)){
            $owningMit=$latestMitByElement[$elementIdx];$elementBytes=GetFlashBytes $owningMit.RecordAddress $elemSize;$elementHex=FormatHexBytes $elementBytes
            $elementAsciiText=""
            foreach($byte in $elementBytes){if($byte-ge32 -and $byte-le126){$elementAsciiText+=[char]$byte}}
            $asciiNote=if($elementAsciiText.Length-gt2){" (ASCII: $elementAsciiText)"}else{""}
            AppendReportLine "- **元素索引 $elementIdx**$asciiNote"
            AppendReportLine "  - MIT @0x$($owningMit.MitAddress.ToString('X5')), 记录 @0x$($owningMit.RecordAddress.ToString('X5'))"
            AppendReportLine "  - 数据: $elementHex"
        }
        AppendReportLine ""
    } else {
        AppendReportLine "### 当前值"; AppendReportLine ""; AppendReportLine "> **所有MIT均为删除标记 (条目已注销)**"; AppendReportLine ""
    }

    AppendReportLine "### 历史记录 (最新在前)"; AppendReportLine ""
    AppendReportLine "| # | MIT地址 | 类型 | 元素索引 | 记录地址 | 数据 |"
    AppendReportLine "|---|----------|------|---------|--------|------|"
    $historyRow=1
    foreach($mit in $mitsSortedNewest){
        if($mit.IsDeleted){
            AppendReportLine "| $historyRow | 0x$($mit.MitAddress.ToString('X5')) | **已删除** | $($mit.ElementIndex) | - | *条目已注销* |"
        } else {
            $recordBytes=GetFlashBytes $mit.RecordAddress $elemSize;$recordHex=FormatHexBytes $recordBytes
            AppendReportLine "| $historyRow | 0x$($mit.MitAddress.ToString('X5')) | 数据 | $($mit.ElementIndex) | 0x$($mit.RecordAddress.ToString('X5')) | $recordHex |"
        }
        $historyRow++
    }
    AppendReportLine ""
}

AppendReportLine "---"; AppendReportLine ""; AppendReportLine "## 全部变动时间线 (按写入先后排序)"; AppendReportLine ""
AppendReportLine "| # | MIT地址 | 条目ID | 元素索引 | 操作 | 记录地址 | 数据 |"
AppendReportLine "|---|----------|---------|---------|------|----------|------|"
$timelineSortedByWriteOrder=$allMits|Sort-Object MitAddress
$timelineRow=1
foreach($mit in $timelineSortedByWriteOrder){
    $entryIdDisplay="0x$($mit.EntryId.ToString('X4')) ($($mit.EntryId))"
    if($mit.IsDeleted){
        AppendReportLine "| $timelineRow | 0x$($mit.MitAddress.ToString('X5')) | $entryIdDisplay | $($mit.ElementIndex) | **删除** | - | *条目已注销* |"
    } else {
        $elemSize=if($elementSizeByEntryId.ContainsKey($mit.EntryId) -and $elementSizeByEntryId[$mit.EntryId]-gt0){$elementSizeByEntryId[$mit.EntryId]}else{64}
        $recordBytes=GetFlashBytes $mit.RecordAddress $elemSize;$recordHex=FormatHexBytes $recordBytes
        AppendReportLine "| $timelineRow | 0x$($mit.MitAddress.ToString('X5')) | $entryIdDisplay | $($mit.ElementIndex) | 写入 | 0x$($mit.RecordAddress.ToString('X5')) | $recordHex |"
    }
    $timelineRow++
}
AppendReportLine ""

AppendReportLine "---"; AppendReportLine ""; AppendReportLine "## 附录: 原始Hex Dump (0x$($recordStartAddr.ToString('X5'))-0x$($recordEndAddr.ToString('X5')))"; AppendReportLine ""; AppendReportLine '```'
for($addr=[int]$recordStartAddr;$addr-le$recordEndAddr;$addr+=16){
    $dumpBytes=GetFlashBytes $addr 16
    $dumpHex="";for($i=0;$i-lt16;$i++){$dumpHex+="{0:X2} "-f$dumpBytes[$i]}
    $dumpAscii="";for($i=0;$i-lt16;$i++){$dumpAscii+=if($dumpBytes[$i]-ge32 -and $dumpBytes[$i]-le126){[char]$dumpBytes[$i]}else{'.'}}
    AppendReportLine($addr.ToString("X5")+": "+$dumpHex.TrimEnd()+"  "+$dumpAscii)
}
AppendReportLine '```'

$outputDir=[System.IO.Path]::GetDirectoryName($Output);if($outputDir -and -not(Test-Path $outputDir)){[void][System.IO.Directory]::CreateDirectory($outputDir)}
[System.IO.File]::WriteAllText($Output,$reportBuilder.ToString(),[System.Text.Encoding]::UTF8)
Write-Host "  报告: $Output ($($reportBuilder.Length) 字符)" -ForegroundColor Green
Write-Host "完成!" -ForegroundColor Green
