#!/usr/bin/env python3
"""Fetch the fixed Gaokun3 driver CABs from the Windows Update FE3 service.

The SOAP request shape and client attributes follow UUPMediaCreator
(https://github.com/matebook-e-go/UUPMediaCreator), Copyright (c) Gustave
Monce and Contributors, distributed under the MIT license. Only the pinned
requests needed for update 200.0.10.0 are implemented here.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import os
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
from pathlib import Path
from xml.sax.saxutils import escape


ENDPOINT = "https://fe3cr.delivery.mp.microsoft.com/ClientWebService/client.asmx"
CLIENT_PROTOCOL = "2.50"
CLIENT_VERSION = "10.0.22666.2483"
DEVICE_FAMILY_GUID = "{e1b94e53-0f20-5d01-abfc-cfb348544a31}"
UPDATE_ID = "a606d559-eafb-4787-96f4-66dc75891849"
UPDATE_REVISION = "1"
UPDATE_VERSION = "200.0.10.0"

USER_AGENT = f"Windows-Update-Agent/10.0.10011.16384 Client-Protocol/{CLIENT_PROTOCOL}"
DOWNLOAD_USER_AGENT = "Windows-Update-Agent/10.0.10011.16384 Client-Protocol/2.1"
ACTION_NAMESPACE = "http://www.microsoft.com/SoftwareDistribution/Server/ClientWebService"
WINDOWS_UPDATE_AUTH_NAMESPACE = "http://schemas.microsoft.com/msus/2014/10/WindowsUpdateAuthorization"

# FE3 uses Microsoft's private ECC product PKI, whose root is trusted by
# Windows but is not part of normal Linux CA bundles. Keep verification on and
# add the public root published at
# https://www.microsoft.com/pkiops/certs/Microsoft%20ECC%20Product%20Root%20Certificate%20Authority%202018.crt
# SHA-256: CACA93B9D23D2B6FA76E8B8471931E0DF3EC6F63AF3CDB8936C41954A1872326
MICROSOFT_ECC_ROOT_2018 = """\
-----BEGIN CERTIFICATE-----
MIIDIzCCAqigAwIBAgIQFJgmZtx8zY9AU2d7uZnshTAKBggqhkjOPQQDAzCBlDEL
MAkGA1UEBhMCVVMxEzARBgNVBAgTCldhc2hpbmd0b24xEDAOBgNVBAcTB1JlZG1v
bmQxHjAcBgNVBAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjE+MDwGA1UEAxM1TWlj
cm9zb2Z0IEVDQyBQcm9kdWN0IFJvb3QgQ2VydGlmaWNhdGUgQXV0aG9yaXR5IDIw
MTgwHhcNMTgwMjI3MjA0MjA4WhcNNDMwMjI3MjA1MDQ2WjCBlDELMAkGA1UEBhMC
VVMxEzARBgNVBAgTCldhc2hpbmd0b24xEDAOBgNVBAcTB1JlZG1vbmQxHjAcBgNV
BAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjE+MDwGA1UEAxM1TWljcm9zb2Z0IEVD
QyBQcm9kdWN0IFJvb3QgQ2VydGlmaWNhdGUgQXV0aG9yaXR5IDIwMTgwdjAQBgcq
hkjOPQIBBgUrgQQAIgNiAATHERYqdh1Wjr65YmXUw8608MMw7I9t1245vMhJq6u4
40N41YEGXe/HfZ/O1rOQdd4MsJDeI7rI0T5n4BmpG4YxHl80Le4X/RX7fieKMqHq
yY/JfhjLLzssSHp9pvQBB6yjgbwwgbkwDgYDVR0PAQH/BAQDAgGGMA8GA1UdEwEB
/wQFMAMBAf8wHQYDVR0OBBYEFEPvcIe4nb/siBncxsRrdQ11NDMIMBAGCSsGAQQB
gjcVAQQDAgEAMGUGA1UdIAReMFwwBgYEVR0gADBSBgwrBgEEAYI3TIN9AQEwQjBA
BggrBgEFBQcCARY0aHR0cDovL3d3dy5taWNyb3NvZnQuY29tL3BraW9wcy9Eb2Nz
L1JlcG9zaXRvcnkuaHRtADAKBggqhkjOPQQDAwNpADBmAjEAocBJRF0yVSfMPpBu
JSKdJFubUTXHkUlJKqP5b08czd2c4bVXyZ7CIkWbBhVwHEW/AjEAxdMo63LHPrCs
Jwl/Yj1geeWS8UUquaUC5GC7/nornGCntZkU8rC+8LsFllZWj8Fo
-----END CERTIFICATE-----
"""


def tls_context() -> ssl.SSLContext:
    context = ssl.create_default_context()
    context.load_verify_locations(cadata=MICROSOFT_ECC_ROOT_2018)
    return context


TLS_CONTEXT = tls_context()

# UUPMediaCreator's Windows Update client ID baseline. The service expects a
# realistic client state; discovered IDs are added on subsequent sync pages.
INSTALLED_NON_LEAF_UPDATE_IDS = [
    1, 2, 3, 10, 11, 17, 19, 2359974, 2359977, 5143990, 5169043, 5169044,
    5169047, 8788830, 8806526, 9125350, 9154769, 10809856, 23110993, 23110994,
    23110995, 23110996, 23110999, 23111000, 23111001, 23111002, 23111003,
    23111004, 24513870, 28880263, 30077688, 30486944, 59830006, 59830007,
    59830008, 60484010, 62450018, 62450019, 62450020, 98959022, 98959023,
    98959024, 98959025, 98959026, 105939029, 105995585, 106017178,
    107825194, 117765322, 129905029, 130040030, 130040031, 130040032,
    130040033, 133399034, 138372035, 138372036, 139536037, 139536038,
    139536039, 139536040, 142045136, 158941041, 158941042, 158941043,
    158941044, 159776047, 160733048, 160733049, 160733050, 160733051,
    160733055, 160733056, 161870057, 161870058, 161870059,
]

# Semantic CAB name -> SHA-256 (base64) from the update's AdditionalDigest.
TARGET_CABS = {
    "qcsubsys_ext_adsp8280.cab": "bF+jdK/jdTtFsSbgTTB4dgJR1QNpAP6ckL7kfCcvywc=",
    "qcsubsys_ext_cdsp8280.cab": "W65m/rupHxFs+/KjBOwca3joJLstCoZAWbt8sFzmhbM=",
    "qcsubsys_ext_scss8280.cab": "QSkdKHXx3WshAPxROvAubf4aD3mZcQITSulXDrhF3+g=",
    "qcdx8280.cab": "12LUjTaej7Vs+cLPN+mdAcsO7yGQ6vNVFFvAeAmaR48=",
    "qctreeextoem8280.cab": "MgWer8MrwUZP0hmR5sETQmE3QW/9wnePym06P+kx0dg=",
    "gfspi.cab": "yr3U+e6EBFY1jlAsiHHyATzAQAQPfqdSqWVPAGwfFA0=",
    "qcsensorsconfigqrd8280.cab": "x/83ZVgd21meh52vAsz8G1dJBy7SdaB3Lwx82jeugTE=",
}


class FetchError(RuntimeError):
    pass


def utc_timestamp() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def local_name(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def find_all(node: ET.Element, name: str) -> list[ET.Element]:
    return [child for child in node.iter() if local_name(child.tag) == name]


def find_one(node: ET.Element, name: str) -> ET.Element:
    for child in node.iter():
        if local_name(child.tag) == name:
            return child
    raise FetchError(f"missing <{name}> in Windows Update response")


def child_text(node: ET.Element, name: str) -> str:
    for child in node:
        if local_name(child.tag) == name:
            return child.text or ""
    raise FetchError(f"missing <{name}> under <{local_name(node.tag)}>")


def device_attributes() -> str:
    # Attribute order and values match UUPMediaCreator's pinned Retail client.
    values = [
        "E:ActivationChannel=OEM:DM",
        "App=WU_OS",
        f"AppVer={CLIENT_VERSION}",
        "AttrDataVer=208",
        "BranchReadinessLevel=CB",
        "CurrentBranch=ni_release",
        "DefaultUserRegion=244",
        "DeviceFamily=Windows.Desktop",
        "DriverPartnerRing=Drivers",
        "FirmwareVersion=7.31.139",
        "FlightContent=Mainline",
        "FlightingBranchName=Retail",
        "FlightRing=Retail",
        f"HidparseDriversVer={CLIENT_VERSION}",
        "InstallationType=Client",
        "InstallDate=1677314327",
        "InstallLanguage=en-US",
        "IsAutopilotRegistered=0",
        "IsCloudDomainJoined=0",
        "IsDeviceRetailDemo=0",
        "IsEdgeWithChromiumInstalled=1",
        "IsFlightingEnabled=0",
        "IsMDMEnrolled=0",
        "IsVbsEnabled=1",
        "OEMModel=Windows Dev Kit 2023",
        "OEMModelBaseBoard=Windows Dev Kit 2023",
        "OEMName_Uncleaned=Microsoft Corporation",
        "OEMSubModel=2043",
        "OSArchitecture=ARM64",
        "OSSkuId=48",
        "OSUILocale=en-US",
        f"OSVersion={CLIENT_VERSION}",
        "ProcessorClockSpeed=1440",
        "ProcessorCores=8",
        "ProcessorIdentifier=ARMv8 (64-bit) Family 8 Model D4B Revision   0",
        "ProcessorManufacturer=Qualcomm Technologies Inc",
        "ProcessorModel=Snapdragon Compute Platform",
        "SecureBootCapable=1",
        "TelemetryLevel=3",
        "TotalPhysicalRAM=32768",
        "TPMVersion=2",
        "UpdateManagementGroup=2",
        "WuClientVer=1101.2301.31021.0",
    ]
    return "&".join(values)


def soap_request(method: str, body: str, secured: bool = False) -> str:
    endpoint = ENDPOINT + ("/secured" if secured else "")
    action = f"{ACTION_NAMESPACE}/{method}"
    request = urllib.request.Request(
        endpoint,
        data=body.encode("utf-8"),
        method="POST",
        headers={
            "Cache-Control": "no-cache",
            "Connection": "keep-alive",
            "Content-Type": "application/soap+xml; charset=utf-8",
            "MS-CV": f"{uuid.uuid4().hex}.1",
            "Pragma": "no-cache",
            "SOAPAction": action,
            "User-Agent": USER_AGENT,
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=120, context=TLS_CONTEXT) as response:
            return response.read().decode("utf-8")
    except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError) as exc:
        raise FetchError(f"FE3 {method} request failed: {exc}") from exc


def soap_header(method: str, destination: str) -> str:
    return f"""\
  <s:Header>
    <a:Action s:mustUnderstand="1">{ACTION_NAMESPACE}/{method}</a:Action>
    <a:MessageID>urn:uuid:{uuid.uuid4()}</a:MessageID>
    <a:To s:mustUnderstand="1">{escape(destination)}</a:To>
    <o:Security s:mustUnderstand="1" xmlns:o="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd">
      <Timestamp xmlns="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">
        <Created>{utc_timestamp()}</Created>
        <Expires>2044-08-02T20:09:03Z</Expires>
      </Timestamp>
      <wuws:WindowsUpdateTicketsToken xmlns:wsu="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd" wsu:id="ClientMSA" xmlns:wuws="{WINDOWS_UPDATE_AUTH_NAMESPACE}"></wuws:WindowsUpdateTicketsToken>
    </o:Security>
  </s:Header>"""


def soap_envelope(method: str, destination: str, body: str) -> str:
    return (
        '<s:Envelope xmlns:a="http://www.w3.org/2005/08/addressing" '
        'xmlns:s="http://www.w3.org/2003/05/soap-envelope">\n'
        + soap_header(method, destination)
        + "\n  <s:Body>\n"
        + body
        + "\n  </s:Body>\n</s:Envelope>"
    )


def get_cookie() -> tuple[str, str]:
    body = f"""\
    <GetCookie xmlns="{ACTION_NAMESPACE}">
      <oldCookie>
        <Expiration>2016-07-27T07:18:09Z</Expiration>
      </oldCookie>
      <lastChange>2015-10-21T17:01:07.1472913Z</lastChange>
      <currentTime>{utc_timestamp()}</currentTime>
      <protocolVersion>{CLIENT_PROTOCOL}</protocolVersion>
    </GetCookie>"""
    response = ET.fromstring(soap_request("GetCookie", soap_envelope("GetCookie", ENDPOINT, body)))
    cookie = find_one(response, "GetCookieResult")
    return child_text(cookie, "EncryptedData"), child_text(cookie, "Expiration")


def render_int_list(values: list[int]) -> str:
    return "\n".join(f"          <int>{value}</int>" for value in values)


def sync_updates(
    cookie: str,
    cookie_expiration: str,
    installed_ids: list[int],
) -> tuple[ET.Element, str, str, list[int]]:
    products = (
        f"PN=Client.OS.rs2.arm64&Branch=ni_release&PrimaryOSProduct=1&Repairable=1&V={CLIENT_VERSION};"
        f"PN={DEVICE_FAMILY_GUID}_arm64&V={UPDATE_VERSION}&Source=SMBIOS;"
    )
    caller_attributes = "E:Interactive=1&IsSeeker=1&SheddingAware=1&Id=UpdateOrchestrator&"
    body = f"""\
    <SyncUpdates xmlns="{ACTION_NAMESPACE}">
      <cookie>
        <Expiration>{escape(cookie_expiration)}</Expiration>
        <EncryptedData>{escape(cookie)}</EncryptedData>
      </cookie>
      <parameters>
        <ExpressQuery>false</ExpressQuery>
        <InstalledNonLeafUpdateIDs>
{render_int_list(installed_ids)}
        </InstalledNonLeafUpdateIDs>
        <OtherCachedUpdateIDs />
        <SkipSoftwareSync>false</SkipSoftwareSync>
        <NeedTwoGroupOutOfScopeUpdates>true</NeedTwoGroupOutOfScopeUpdates>
        <AlsoPerformRegularSync>false</AlsoPerformRegularSync>
        <ComputerSpec />
        <ExtendedUpdateInfoParameters>
          <XmlUpdateFragmentTypes>
            <XmlUpdateFragmentType>Extended</XmlUpdateFragmentType>
            <XmlUpdateFragmentType>LocalizedProperties</XmlUpdateFragmentType>
            <XmlUpdateFragmentType>Eula</XmlUpdateFragmentType>
            <XmlUpdateFragmentType>Published</XmlUpdateFragmentType>
            <XmlUpdateFragmentType>Core</XmlUpdateFragmentType>
          </XmlUpdateFragmentTypes>
          <Locales>
            <string>en-US</string>
            <string>en</string>
          </Locales>
        </ExtendedUpdateInfoParameters>
        <ClientPreferredLanguages />
        <ProductsParameters>
          <SyncCurrentVersionOnly>true</SyncCurrentVersionOnly>
          <DeviceAttributes>{escape(device_attributes())}</DeviceAttributes>
          <CallerAttributes>{escape(caller_attributes)}</CallerAttributes>
          <Products>{escape(products)}</Products>
        </ProductsParameters>
      </parameters>
    </SyncUpdates>"""
    response = ET.fromstring(
        soap_request("SyncUpdates", soap_envelope("SyncUpdates", ENDPOINT, body))
    )
    result = find_one(response, "SyncUpdatesResult")

    seen_ids = {
        int(child_text(update, "ID").strip())
        for update in find_all(result, "Update")
        if child_text(update, "ID").strip().isdigit()
    }
    new_cookie = find_one(result, "NewCookie")
    return (
        result,
        child_text(new_cookie, "EncryptedData"),
        child_text(new_cookie, "Expiration"),
        sorted(seen_ids),
    )


def parse_update_fragments(result: ET.Element) -> tuple[str, list[str]]:
    numeric_update_id = None
    fragments: list[str] = []

    # NewUpdates carries the update identity in the shallow update XML, while
    # the ExtendedUpdateInfo entries carry the larger metadata fragments under
    # the numeric update moniker.
    for update_info in find_all(result, "UpdateInfo"):
        fragment = child_text(update_info, "Xml")
        if UPDATE_ID.lower() in fragment.lower():
            numeric_update_id = child_text(update_info, "ID").strip()
            break

    if numeric_update_id is None:
        raise FetchError(f"Windows Update response did not contain update {UPDATE_ID}")

    for update in find_all(result, "Update"):
        if child_text(update, "ID").strip() == numeric_update_id:
            fragments.append(child_text(update, "Xml"))

    if not fragments:
        raise FetchError(f"Windows Update response had no metadata for update {numeric_update_id}")
    return numeric_update_id, fragments


def target_file_digests(fragments: list[str]) -> dict[str, str]:
    metadata = ET.fromstring("<root>" + "".join(fragments) + "</root>")
    found: dict[str, str] = {}

    for file_node in find_all(metadata, "File"):
        digest = file_node.attrib.get("Digest", "")
        for additional in find_all(file_node, "AdditionalDigest"):
            if additional.attrib.get("Algorithm", "").upper() != "SHA256":
                continue
            for semantic_name, expected in TARGET_CABS.items():
                if (additional.text or "").strip() == expected:
                    if semantic_name in found:
                        raise FetchError(f"multiple update files matched {semantic_name}")
                    found[semantic_name] = digest

    missing = sorted(set(TARGET_CABS) - set(found))
    if missing:
        raise FetchError("update metadata did not contain: " + ", ".join(missing))
    return found


def get_file_urls() -> dict[str, dict[str, str]]:
    body = f"""\
    <GetExtendedUpdateInfo2 xmlns="{ACTION_NAMESPACE}">
      <updateIDs>
        <UpdateIdentity>
          <UpdateID>{UPDATE_ID}</UpdateID>
          <RevisionNumber>{UPDATE_REVISION}</RevisionNumber>
        </UpdateIdentity>
      </updateIDs>
      <infoTypes>
        <XmlUpdateFragmentType>FileUrl</XmlUpdateFragmentType>
        <XmlUpdateFragmentType>FileDecryption</XmlUpdateFragmentType>
        <XmlUpdateFragmentType>EsrpDecryptionInformation</XmlUpdateFragmentType>
      </infoTypes>
      <deviceAttributes>{escape(device_attributes())}</deviceAttributes>
    </GetExtendedUpdateInfo2>"""
    destination = ENDPOINT + "/secured"
    response = ET.fromstring(
        soap_request(
            "GetExtendedUpdateInfo2",
            soap_envelope("GetExtendedUpdateInfo2", destination, body),
            secured=True,
        )
    )

    locations: dict[str, dict[str, str]] = {}
    for location in find_all(response, "FileLocation"):
        digest = child_text(location, "FileDigest")
        encrypted = ""
        for child in location:
            if local_name(child.tag) == "EsrpDecryptionInformation":
                encrypted = (child.text or "").strip()
        locations[digest] = {
            "url": child_text(location, "Url"),
            "encrypted": encrypted,
        }
    return locations


def check_url(url: str) -> None:
    query = urllib.parse.parse_qs(urllib.parse.urlsplit(url).query)
    values = query.get("P1")
    if not values:
        raise FetchError("Windows Update URL does not contain a P1 expiration")
    expiration = int(values[0])
    remaining = expiration - int(time.time())
    if remaining <= 0:
        raise FetchError(f"Windows Update URL already expired {-remaining} seconds ago")
    if remaining > 3600:
        raise FetchError(f"unexpected Windows Update URL lifetime: {remaining} seconds")


def download_one(
    output_dir: Path,
    semantic_name: str,
    expected_sha256_base64: str,
    expected_sha1_base64: str,
    url: str,
) -> tuple[str, int]:
    temp_path = output_dir / f".{semantic_name}.part"
    final_path = output_dir / semantic_name
    request = urllib.request.Request(url, headers={"User-Agent": DOWNLOAD_USER_AGENT})
    last_error = None

    # CDN responses are occasionally truncated without an exception. Retry
    # from zero, checking the advertised length and both fixed digests.
    for _ in range(3):
        temp_path.unlink(missing_ok=True)
        total = 0
        sha256 = hashlib.sha256()
        sha1 = hashlib.sha1()

        try:
            with urllib.request.urlopen(request, timeout=180, context=TLS_CONTEXT) as response:
                content_length = response.headers.get("Content-Length")
                with temp_path.open("wb") as destination:
                    while chunk := response.read(1024 * 1024):
                        destination.write(chunk)
                        sha256.update(chunk)
                        sha1.update(chunk)
                        total += len(chunk)
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError) as exc:
            last_error = f"download failed: {exc}"
            continue

        if content_length is not None and total != int(content_length):
            last_error = f"truncated response: got {total} of {content_length} bytes"
            continue

        actual_sha256 = base64.b64encode(sha256.digest()).decode()
        actual_sha1 = base64.b64encode(sha1.digest()).decode()
        if actual_sha256 != expected_sha256_base64:
            last_error = f"SHA-256 mismatch: got {actual_sha256}, expected {expected_sha256_base64}"
            continue
        if actual_sha1 != expected_sha1_base64:
            last_error = f"Windows Update digest mismatch: got {actual_sha1}, expected {expected_sha1_base64}"
            continue

        os.chmod(temp_path, 0o444)
        temp_path.replace(final_path)
        return semantic_name, total

    temp_path.unlink(missing_ok=True)
    raise FetchError(f"{semantic_name}: {last_error}")


def fetch(output_dir: Path) -> None:
    output_dir.mkdir(parents=True, exist_ok=True)
    cookie, cookie_expiration = get_cookie()
    installed_ids = list(dict.fromkeys(INSTALLED_NON_LEAF_UPDATE_IDS))
    result = None
    fragments: list[str] = []

    # The pinned update is present on the first page today. Keep requesting
    # pages with the returned cookie so a harmless pagination change does not
    # force a protocol rewrite.
    for _ in range(20):
        result, cookie, cookie_expiration, discovered = sync_updates(
            cookie, cookie_expiration, installed_ids
        )
        try:
            _, fragments = parse_update_fragments(result)
            if target_file_digests(fragments):
                break
        except FetchError:
            fragments = []
        if not discovered:
            break
        new_ids = set(discovered) - set(installed_ids)
        if not new_ids:
            break
        installed_ids.extend(sorted(new_ids))

    if not fragments:
        raise FetchError("Windows Update did not return the pinned update metadata")

    target_digests = target_file_digests(fragments)
    locations = get_file_urls()
    downloads: list[tuple[str, str, str, str]] = []
    for semantic_name, sha256_value in TARGET_CABS.items():
        digest = target_digests[semantic_name]
        location = locations.get(digest)
        if location is None:
            raise FetchError(f"FE3 returned no download URL for {semantic_name}")
        if location["encrypted"]:
            raise FetchError(f"{semantic_name} uses unsupported ESRP encryption")
        check_url(location["url"])
        downloads.append((semantic_name, sha256_value, digest, location["url"]))

    with ThreadPoolExecutor(max_workers=len(downloads)) as executor:
        futures = {
            executor.submit(download_one, output_dir, *download): download[0]
            for download in downloads
        }
        for future in as_completed(futures):
            name, size = future.result()
            print(f"downloaded {name}: {size} bytes", file=sys.stderr, flush=True)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path, help="directory in which to store the verified CABs")
    args = parser.parse_args()
    fetch(args.output)


if __name__ == "__main__":
    main()
