param([switch]$BuildOnly)
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
[void](New-Item -ItemType Directory -Force work)
function Get-VerifiedFile($path,$url,$sha){
    if(!(Test-Path -LiteralPath $path)){
        & curl.exe --fail --location --proto '=https' --proto-redir '=https' --retry 2 --output "$path.part" $url
        if($LASTEXITCODE -or (Get-FileHash "$path.part").Hash -ne $sha){throw "Download failed verification: $path"}
        Move-Item -LiteralPath "$path.part" -Destination $path
    }
    if((Get-FileHash $path).Hash -ne $sha){throw "Unexpected file: $path"}
}
Get-VerifiedFile work/webview2.zip 'https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.3405.78/microsoft.web.webview2.1.0.3405.78.nupkg' 'D035807B2AABA871E8C014759626F566E96934E6CE6F0587056EE81D5228C373'
Expand-Archive work/webview2.zip work/webview2 -Force
Copy-Item work/webview2/lib/net462/Microsoft.Web.WebView2.*.dll .
Copy-Item work/webview2/build/native/x64/WebView2Loader.dll .
if($BuildOnly){return}
Get-VerifiedFile work/llama.zip 'https://github.com/ggml-org/llama.cpp/releases/download/b13520/llama-b13520-bin-win-cpu-x64.zip' 'B6725C483C63F6250DE49A08EDA64C672FDc040c9f6fbbb1bd6cfff0c9a8448a'
Expand-Archive work/llama.zip runtime -Force
Get-VerifiedFile 'Qwen3-4B-Instruct-2507-Q4_K_M.gguf' 'https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/a06e946bb6b655725eafa393f4a9745d460374c9/Qwen3-4B-Instruct-2507-Q4_K_M.gguf' '3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597'
