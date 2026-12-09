#pragma once
// Explicit opt-in capture of the actual runtime viewport. Normal play has no readback.
#include "Render/RenderDevice.h"
#include "Render/Texture2D.h"
#include <wincodec.h>
#include <filesystem>
#include <format>
#pragma comment(lib,"windowscodecs.lib")
inline const std::filesystem::path& MechaCaptureDirectory()
{
    static const std::filesystem::path Path=[](){wchar_t Buffer[4096]{};DWORD N=GetEnvironmentVariableW(L"KRS_MECHA_CAPTURE",Buffer,4096);return N>0&&N<4096?std::filesystem::path(Buffer):std::filesystem::path();}();
    return Path;
}
inline void CaptureMechaViewport(FTexture2D* Source)
{
    if(MechaCaptureDirectory().empty()||!Source)return;
    static int Index=0;
    static ComPtr<ID3D11Texture2D> Staging;
    static UINT Width=0,Height=0;
    const auto Format=Source->GetFormat();
    if(Format!=DXGI_FORMAT_R8G8B8A8_UNORM&&Format!=DXGI_FORMAT_B8G8R8A8_UNORM){KRS_LOG(Error,"[MechaCapture] unsupported format {}",int(Format));return;}
    auto* Device=FRenderDevice::Get()->GetDevice();auto* Context=FRenderDevice::Get()->GetContext();
    if(!Staging||Width!=Source->GetWidth()||Height!=Source->GetHeight())
    {
        Width=Source->GetWidth();Height=Source->GetHeight();Staging.Reset();
        D3D11_TEXTURE2D_DESC Desc{};Desc.Width=Width;Desc.Height=Height;Desc.MipLevels=Desc.ArraySize=1;Desc.Format=Format;Desc.SampleDesc.Count=1;Desc.Usage=D3D11_USAGE_STAGING;Desc.CPUAccessFlags=D3D11_CPU_ACCESS_READ;
        if(FAILED(Device->CreateTexture2D(&Desc,nullptr,&Staging)))return;
        std::filesystem::create_directories(MechaCaptureDirectory());
    }
    Context->CopyResource(Staging.Get(),Source->GetRawPtr());D3D11_MAPPED_SUBRESOURCE Map{};
    if(FAILED(Context->Map(Staging.Get(),0,D3D11_MAP_READ,0,&Map)))return;
    std::vector<uint8> Pixels(size_t(Width)*Height*4);
    for(UINT Y=0;Y<Height;++Y)
    {
        auto* Row=Pixels.data()+size_t(Y)*Width*4;memcpy(Row,static_cast<const uint8*>(Map.pData)+Y*Map.RowPitch,Width*4);
        for(UINT X=0;X<Width;++X){if(Format==DXGI_FORMAT_R8G8B8A8_UNORM)std::swap(Row[X*4],Row[X*4+2]);Row[X*4+3]=255;}
    }
    Context->Unmap(Staging.Get(),0);
    const HRESULT Init=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
    bool OK=false;
    {
        ComPtr<IWICImagingFactory> Factory;ComPtr<IWICStream> Stream;ComPtr<IWICBitmapEncoder> Encoder;ComPtr<IWICBitmapFrameEncode> Frame;
        WICPixelFormatGUID Pixel=GUID_WICPixelFormat32bppBGRA;const auto File=MechaCaptureDirectory()/std::format("frame_{:05}.png",Index);
        OK=SUCCEEDED(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&Factory)))&&SUCCEEDED(Factory->CreateStream(&Stream))&&SUCCEEDED(Stream->InitializeFromFilename(File.c_str(),GENERIC_WRITE))&&SUCCEEDED(Factory->CreateEncoder(GUID_ContainerFormatPng,nullptr,&Encoder))&&SUCCEEDED(Encoder->Initialize(Stream.Get(),WICBitmapEncoderNoCache))&&SUCCEEDED(Encoder->CreateNewFrame(&Frame,nullptr))&&SUCCEEDED(Frame->Initialize(nullptr))&&SUCCEEDED(Frame->SetSize(Width,Height))&&SUCCEEDED(Frame->SetPixelFormat(&Pixel))&&SUCCEEDED(Frame->WritePixels(Height,Width*4,UINT(Pixels.size()),Pixels.data()))&&SUCCEEDED(Frame->Commit())&&SUCCEEDED(Encoder->Commit());
    }
    if(SUCCEEDED(Init))CoUninitialize();
    if(!OK){KRS_LOG(Error,"[MechaCapture] frame write failed {}",Index);RequestEngineExit("capture failed");return;}
    ++Index;
    if(Index==360){KRS_LOG(Info,"[MechaCapture] complete: {} frames at 30fps",Index);RequestEngineExit("capture complete");}
}
