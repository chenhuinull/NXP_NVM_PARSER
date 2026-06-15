# NvmStart/NvmEnd 由 Drag_Hex_Here.bat 文件名传入，格式: Drag_Hex_Here_0xEE000-0xFDFFF.bat
param([Parameter(Mandatory=$true,Position=0)][string]$HexFile, [int]$NvmStart, [int]$NvmEnd, [string]$Output="NVM_Report.md")

function GB($a){if($mem.ContainsKey($a)){$mem[$a]}else{0xFF}}
function GBA($s,$c){$r=@();for($i=0;$i-lt$c;$i++){$r+=GB($s+$i)};return $r}
function U16($b,$o){$b[$o]+$b[$o+1]*256}
function U32($a){$b=GBA $a 4;$b[0]+$b[1]*256+$b[2]*65536+$b[3]*16777216}
function FH($b){($b|%{"{0:X2}"-f$_})-join' '}

Write-Host "[1/7] 解析HEX文件..." -ForegroundColor Cyan
$mem=@{};$ex=0;$rd=[System.IO.StreamReader]::new($HexFile)
while(($ln=$rd.ReadLine())-ne$null){$ln=$ln.Trim();if($ln.Length-lt11-or$ln[0]-ne':'){continue};$bc=[Convert]::ToInt32($ln.Substring(1,2),16);$ad=[Convert]::ToInt32($ln.Substring(3,4),16);$rt=[Convert]::ToInt32($ln.Substring(7,2),16);if($rt-eq0){$fa=$ex+$ad;for($i=0;$i-lt$bc;$i++){$mem[$fa+$i]=[Convert]::ToInt32($ln.Substring(9+$i*2,2),16)}}elseif($rt-eq4){$ex=[Convert]::ToInt32($ln.Substring(9,$bc*2),16)*65536}}
$rd.Close();Write-Host "  读取 $($mem.Count) 字节"

Write-Host "[2/7] 扫描NVM页面..." -ForegroundColor Cyan
$TS=$NvmEnd-$NvmStart+1;$HS=$TS/2
$P1S=$NvmStart;$P1E=$NvmStart+$HS-1;$P2S=$NvmStart+$HS;$P2E=$NvmEnd
$p1b=$false;for($a=$P1S;$a-le$P1E;$a++){if((GB $a)-ne0xFF){$p1b=$true;break}}
$p2b=$false;for($a=$P2S;$a-le$P2E;$a++){if((GB $a)-ne0xFF){$p2b=$true;break}}
$actPg=0;$aS=0;$aE=0;$aPC=0;$aTV=0
# Pick page with higher PC (PC increments on each page copy); blank pages have PC=0xFFFFFFFF
$pc1=if($p1b){U32 $P1S}else{0xFFFFFFFE}
$pc2=if($p2b){U32 $P2S}else{0xFFFFFFFE}
if($pc1 -eq 0xFFFFFFFF){$p1b=$false}; if($pc2 -eq 0xFFFFFFFF){$p2b=$false}
if($p1b -and $p2b){if($pc1 -gt $pc2){$actPg=1;$aS=$P1S;$aE=$P1E}else{$actPg=2;$aS=$P2S;$aE=$P2E}}
elseif($p1b){$actPg=1;$aS=$P1S;$aE=$P1E}
elseif($p2b){$actPg=2;$aS=$P2S;$aE=$P2E}
$aPC=U32 $aS;$aTV=U32 ($aS+4)
if($actPg -eq 0){
    Write-Host "  NVM区域为空，无可解析数据" -ForegroundColor Yellow
    exit 0
}
$endPC=U32 ($aE-15);$endTV=U32 ($aE-11)
$valid=($aPC-eq$endPC)
Write-Host "  活动页: 页面$actPg (0x$($aS.ToString('X5'))-0x$($aE.ToString('X5')))"
Write-Host "  PC=$aPC  表版本=$aTV  有效=$valid"

Write-Host "[3/7] 识别布局..." -ForegroundColor Cyan
$mitStart=0;$hdEnd=$aS+15
for($a=$aS+16;$a-lt$aE;$a+=16){
    $vs=GB $a;$ve=GB ($a+7)
    if($vs-eq$ve -and ($vs-eq0xAA -or $vs-eq0x55)){$mitStart=$a;break}
}
$lastMIT=0
for($a=$mitStart;$a-lt$aE-8;$a+=16){
    $vs=GB $a;$ve=GB ($a+7)
    if($vs-eq$ve -and ($vs-eq0xAA -or $vs-eq0x55)){$lastMIT=$a}
}
$mitEnd=$lastMIT+7
$recStart=0
for($a=$mitEnd+1;$a-lt$aE-16;$a++){if((GB $a)-ne0xFF){$recStart=$a;break}}
$recEnd=0
for($a=$aE-17;$a-gt$mitEnd;$a--){if((GB $a)-ne0xFF){$recEnd=$a;break}}
if($recStart-eq0){$recStart=$recEnd}
Write-Host "  MIT区: 0x$($mitStart.ToString('X5'))-0x$($mitEnd.ToString('X5'))"
Write-Host "  数据区: 0x$($recStart.ToString('X5'))-0x$($recEnd.ToString('X5'))"

Write-Host "[4/7] 解析Flash NVM表..." -ForegroundColor Cyan
$tblStart=0;$tblEnd=0;$tblEntries=@()
for($a=$aS+16;$a-lt$mitStart-8;$a++){
    if((GB $a)-eq0x54 -and (GB ($a+1))-eq0x42){$tblStart=$a;break}
}
if($tblStart-gt0){
    for($a=$tblStart+2;$a-lt$mitStart-2;$a++){
        if((GB $a)-eq0x54 -and (GB ($a+1))-eq0x42){$tblEnd=$a;break}
    }
    if($tblEnd-gt$tblStart){
        $entryOffset=$tblStart+2
        while($entryOffset+7 -le $tblEnd){
            $rb=GBA $entryOffset 8
            $eid=U16 $rb 0
            if($eid -eq 0xFFFE -or $eid -eq 0xFFFF){$entryOffset+=8;continue}
            $ety=U16 $rb 2; $ecnt=U16 $rb 4; $esz=U16 $rb 6
            $etyStr=switch($ety){0{"镜像"}1{"非镜像"}2{"非镜像+自动恢复"}default{"类型$ety"}}
            $tblEntries+=@{EntryID=$eid;Type=$ety;TypeStr=$etyStr;ElemCnt=$ecnt;ElemSz=$esz}
            $entryOffset+=8
        }
    }
}
Write-Host "  Flash表条目: $($tblEntries.Count) 个"

Write-Host "[5/7] 解析MIT..." -ForegroundColor Cyan
$allM=@();$datM=@();$delM=@()
for($a=$mitStart;$a-le$mitEnd;$a+=16){
    $vs=GB $a;$ve=GB ($a+7)
    if($vs-ne$ve -or ($vs-ne0xAA -and $vs-ne0x55)){continue}
    $rb=GBA $a 8
    $EID=U16 $rb 1;$EIX=U16 $rb 3;$ROF=U16 $rb 5
    $isD=($ROF-eq0)
    $obj=[PSCustomObject]@{
        MA=$a;EID=$EID;EIX=$EIX;ROF=$ROF
        RA=$(if($isD){0}else{$aS+$ROF})
        RT=$(if($vs-eq0x55){"完整"}else{"单个"})
        D=$isD
    }
    $allM+=$obj
    if($isD){$delM+=$obj}else{$datM+=$obj}
}
Write-Host "  总计: $($allM.Count) (数据: $($datM.Count), 删除: $($delM.Count))"

Write-Host "[6/7] 计算元素大小..." -ForegroundColor Cyan
$esz=@{}
foreach($te in $tblEntries){
    $esz[$te.EntryID]=$te.ElemSz
}
$raSet=@{};foreach($o in $datM){$raSet[$o.RA]=$true};$ras=@($raSet.Keys|Sort)
$rsz=@{}
foreach($ra in $ras){
    $sz=0
    $nextRa=$ras|?{$_ -gt $ra}|Select -First 1
    $maxGap=256;if($nextRa){$maxGap=[Math]::Min(256,$nextRa-$ra)}
    while($sz -lt $maxGap){
        $b=GB($ra+$sz)
        if($b -eq 0xFF -and (GB($ra+$sz+1)) -eq 0xFF){break}
        $sz++
    }
    $rsz[$ra]=[Math]::Max(1,$sz)
}
$grp=$allM|Group EID|Sort{[int]$_.Name}
foreach($g in $grp){
    $eid=[int]$g.Name
    if($esz.ContainsKey($eid) -and $esz[$eid]-gt0){continue}
    $sl=@()
    foreach($o in $g.Group){
        if(-not$o.D -and $rsz.ContainsKey($o.RA)){$sl+=$rsz[$o.RA]}
    }
    $sl=@($sl|?{$_-gt0})
    if($sl.Count-gt0){$esz[$eid]=[int](($sl|Group|Sort Count -Desc|Select -First 1).Name)}
    else{$esz[$eid]=0}
}
Write-Host "  $($grp.Count) 个条目"

Write-Host "[7/7] 生成报告..." -ForegroundColor Cyan
$sb=New-Object System.Text.StringBuilder
function A($t){[void]$sb.AppendLine($t)}
A "# NXP NVM Flash 分析报告"; A ""
A "**文件**: $(Split-Path $HexFile -Leaf)"
A "**NVM区域**: 0x$($NvmStart.ToString('X5')) - 0x$($NvmEnd.ToString('X5'))"
A "**日期**: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"; A ""

A "## 概览"; A ""
A "| 项目 | 详情 |"
A "|------|------|"
A "| 页面1 ($(if($p1b){'活动'}else{'空白'})) | 0x$($P1S.ToString('X5'))-0x$($P1E.ToString('X5')), PC=$(U32 $P1S), TV=$(U32 ($P1S+4)), EndPC=$(U32 ($P1E-15)), $(if((U32 $P1S)-eq(U32 ($P1E-15))){'有效'}else{'无效'}) |"
A "| 页面2 ($(if($p2b){'活动'}else{'空白'})) | 0x$($P2S.ToString('X5'))-0x$($P2E.ToString('X5')), PC=$(U32 $P2S), TV=$(U32 ($P2S+4)), EndPC=$(U32 ($P2E-15)), $(if((U32 $P2S)-eq(U32 ($P2E-15))){'有效'}else{'无效'}) |"
A "| NVM页头 | PC(4B) + TableVersion(4B) + 填充(8B) = 16B，页首页尾各一份 |"
A "| MIT区域 | 0x$($mitStart.ToString('X5')) - 0x$($mitEnd.ToString('X5')) (每个8B, 16B对齐) |"
A "| 记录数据 | 0x$($recStart.ToString('X5')) - 0x$($recEnd.ToString('X5')) |"
A "| MIT总数 | $($allM.Count) (数据: $($datM.Count), 删除: $($delM.Count)) |"
A "| 唯一条目 | $($grp.Count) |"; A ""

if($tblEntries.Count-gt0){
    A "## Flash NVM表"; A ""
    A "| 条目ID | 类型 | 元素数 | 元素大小 |"
    A "|------|------|---------|--------|"
    foreach($te in $tblEntries){
        A "| 0x$($te.EntryID.ToString('X4')) | $($te.TypeStr) | $($te.ElemCnt) | $($te.ElemSz) |"
    }
    A ""
}

A "## 条目摘要"; A ""
A "| 条目ID | MIT数 | 数据 | 删除 | 元素大小 | 元素索引范围 | 最新记录 |"
A "|---------|------|------|-----|--------|---------------|---------------|"
foreach($g in $grp){
    $EID=[int]$g.Name;$allC=$g.Group.Count
    $dC=($g.Group|?{-not$_.D}).Count;$xC=($g.Group|?{$_.D}).Count
    $sz=if($esz.ContainsKey($EID)){$esz[$EID]}else{0}
    $minE=($g.Group|Measure EIX -Min).Minimum;$maxE=($g.Group|Measure EIX -Max).Maximum
    $st=$g.Group|Sort MA -Desc
    $lr=if($st[0].D){"--"}else{"0x$($st[0].RA.ToString('X5'))"}
    A "| 0x$($EID.ToString('X4')) ($EID) | $allC | $dC | $xC | $sz | $minE-$maxE | $lr |"
}
A ""

foreach($g in $grp){
    $EID=[int]$g.Name;$ml=@($g.Group|Sort MA -Desc);$do=@($ml|?{-not$_.D});$xo=@($ml|?{$_.D})
    $sz=if($esz.ContainsKey($EID) -and $esz[$EID]-gt0){$esz[$EID]}else{64}
    $tblInfo=""
    if($tblEntries.Count-gt0){
        $te=$tblEntries|?{$_.EntryID -eq $EID}
        if($te){$tblInfo=" (Flash表: $($te.TypeStr), 元素数=$($te.ElemCnt), 元素大小=$($te.ElemSz))"}
    }
    A "---"; A ""; A "## 条目 ID: 0x$($EID.ToString('X4')) ($EID)$tblInfo"; A ""
    A "| 属性 | 值 |"; A "|------|----|"
    A "| MIT总数 | $($ml.Count) |"; A "| 数据记录 | $($do.Count) |"
    $dd=if($xo.Count-gt0){"$($xo.Count) (recordOffset=0x0000 = 已注销)"}else{"无"}
    A "| 删除标记 | $dd |"
    A "| 推断元素大小 | $sz 字节 |"; A ""

    if($do.Count-gt0){
        $mLA=@{}
        foreach($o in $do){
            $ei=$o.EIX
            if(-not$mLA.ContainsKey($ei) -or $o.MA-gt$mLA[$ei].MA){$mLA[$ei]=$o}
        }
        $mxI=($mLA.Keys|Measure -Max).Maximum;$tS=($mxI+1)*$sz
        $cD=@(0xFF)*$tS
        foreach($kv in $mLA.GetEnumerator()){
            $ei=$kv.Key;$ov=$kv.Value
            $b=GBA $ov.RA $sz
            for($i=0;$i-lt$b.Length -and ($ei*$sz+$i)-lt$cD.Length;$i++){
                $cD[$ei*$sz+$i]=$b[$i]
            }
        }
        A "### 当前值 (从 $($mLA.Count) 个最新MIT重建)"; A ""; A '```'
        $h=""
        for($i=0;$i-lt$cD.Length;$i++){$h+="{0:X2} "-f$cD[$i]}
        A $h.TrimEnd()
        A '```'; A ""
        A "### 逐元素值"; A ""
        foreach($ei in ($mLA.Keys|Sort)){
            $ov=$mLA[$ei];$ed=GBA $ov.RA $sz;$eh=FH $ed
            $as=""
            foreach($b in $ed){if($b-ge32 -and $b-le126){$as+=[char]$b}}
            $an=if($as.Length-gt2){" (ASCII: $as)"}else{""}
            A "- **元素索引 $ei**$an"
            A "  - MIT @0x$($ov.MA.ToString('X5')), 记录 @0x$($ov.RA.ToString('X5'))"
            A "  - 数据: $eh"
        }
        A ""
    } else {
        A "### 当前值"; A ""; A "> **所有MIT均为删除标记 (条目已注销)**"; A ""
    }

    A "### 历史记录 (最新在前)"; A ""
    A "| # | MIT地址 | 类型 | 元素索引 | 记录地址 | 数据 |"
    A "|---|----------|------|---------|--------|------|"
    $idx=1
    foreach($o in $ml){
        if($o.D){
            A "| $idx | 0x$($o.MA.ToString('X5')) | **已删除** | $($o.EIX) | - | *条目已注销* |"
        } else {
            $rd=GBA $o.RA $sz;$rh=FH $rd
            A "| $idx | 0x$($o.MA.ToString('X5')) | 数据 | $($o.EIX) | 0x$($o.RA.ToString('X5')) | $rh |"
        }
        $idx++
    }
    A ""
}

A "---"; A ""; A "## 附录: 原始Hex Dump (0x$($recStart.ToString('X5'))-0x$($recEnd.ToString('X5')))"; A ""; A '```'
for($a=[int]$recStart;$a-le$recEnd;$a+=16){
    $lb=GBA $a 16
    $hx="";for($i=0;$i-lt16;$i++){$hx+="{0:X2} "-f$lb[$i]}
    $asc="";for($i=0;$i-lt16;$i++){$asc+=if($lb[$i]-ge32 -and $lb[$i]-le126){[char]$lb[$i]}else{'.'}}
    A($a.ToString("X5")+": "+$hx.TrimEnd()+"  "+$asc)
}
A '```'

[System.IO.File]::WriteAllText($Output,$sb.ToString(),[System.Text.Encoding]::UTF8)
Write-Host "  报告: $Output ($($sb.Length) 字符)" -ForegroundColor Green

# JSON
$jp=[System.IO.Path]::ChangeExtension($Output,".json")
$ej=@()
foreach($g in $grp){
    $EID=[int]$g.Name;$do=@($g.Group|?{-not$_.D})
    $mLA=@{}
    foreach($o in $do){
        $ei=$o.EIX
        if(-not$mLA.ContainsKey($ei)-or$o.MA-gt$mLA[$ei].MA){$mLA[$ei]=$o}
    }
    $ch=""
    foreach($ei in ($mLA.Keys|Sort)){
        $ov=$mLA[$ei]
        $sz=$esz[$EID];if($sz-le0){$sz=64}
        $ch+=FH(GBA $ov.RA $sz)
        if($ei-ne($mLA.Keys|Sort)[-1]){$ch+=" | "}
    }
    $te=$tblEntries|?{$_.EntryID -eq $EID}
    $ej+=@{EntryID=$EID;TotalMITs=$g.Group.Count;DataMITs=$do.Count;DeletionMITs=($g.Group|?{$_.D}).Count
        ElemSize=$esz[$EID];ElemIdxMin=($g.Group|Measure EIX -Min).Minimum;ElemIdxMax=($g.Group|Measure EIX -Max).Maximum
        CurrentValueHex=$ch;EntryType=if($te){$te.TypeStr}else{"未知"}}
}
@{HexFile=$HexFile;Date=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss');NvmStart="0x$($NvmStart.ToString('X5'))";NvmEnd="0x$($NvmEnd.ToString('X5'))"
    ActivePage=$actPg;PageCounter=$aPC;TableVersion=$aTV;PageValid=$valid
    TotalMITs=$allM.Count;DataMITs=$datM.Count;DeletionMITs=$delM.Count;UniqueEntries=$grp.Count
    FlashTableEntries=$tblEntries.Count;Entries=$ej}|ConvertTo-Json -Depth 4|Out-File $jp -Encoding utf8
Write-Host "  JSON: $jp" -ForegroundColor Green
Write-Host "完成!" -ForegroundColor Green
