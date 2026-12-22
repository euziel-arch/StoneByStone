cd "%~dp0"
mkdir Objects\temp\build\python
robocopy python Objects\temp\build\python *.py requirements.txt /S
ren Objects\temp\build StoneByStone
cd Objects\temp\StoneByStone
"C:\Program Files\7-Zip\7z.exe" a -tzip ..\StoneByStone_windows_update.zip *
cd ..\..\..\
mkdir Objects\temp\StoneByStone\example_tif
mkdir Objects\temp\StoneByStone\models
copy ..\..\..\example.tfw Objects\temp\StoneByStone\example_tif\
copy ..\..\..\example.tif Objects\temp\StoneByStone\example_tif\
copy models\model_top_30m.* Objects\temp\StoneByStone\models\
cd Objects\temp
"C:\Program Files\7-Zip\7z.exe" a -tzip StoneByStone_windows.zip StoneByStone
start "" ""